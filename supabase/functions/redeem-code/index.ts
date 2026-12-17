// Aimely 会员兑换码核销
// App 会员中心输入兑换码 -> 带用户 JWT 调用本函数:
// 1) 原子核销 redeem_codes (used_at 为空才成功, 一次性);
// 2) 按 days 给情侣码开通/顺延会员, 写 couple_members;
// 3) 经公开 MQTT retain 同步 {type:'member'} 到情侣码频道, 对方离线重连也能收到。
// 前置: 先在 SQL Editor 执行 supabase/redeem_codes.sql 建表。
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

// 最小 MQTT 3.1.1 发布 (QoS0, retain), 经 EMQX 公开 broker WSS
async function mqttRetain(topic: string, payload: string): Promise<void> {
  const enc = new TextEncoder();
  const str = (s: string) => {
    const b = enc.encode(s);
    return [b.length >> 8, b.length & 0xff, ...b];
  };
  const packet = (type: number, body: number[]) => {
    const len: number[] = [];
    let n = body.length;
    do {
      let d = n % 128;
      n = Math.floor(n / 128);
      if (n > 0) d |= 0x80;
      len.push(d);
    } while (n > 0);
    return new Uint8Array([type, ...len, ...body]);
  };
  const ws = new WebSocket("wss://broker.emqx.io:8084/mqtt", "mqtt");
  ws.binaryType = "arraybuffer";
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error("mqtt timeout")), 6000);
    ws.onopen = () => {
      // CONNECT: MQTT/4, clean session, keepalive 30
      ws.send(packet(0x10, [
        ...str("MQTT"), 4, 0x02, 0, 30,
        ...str(`xfk-redeem-${Math.random().toString(36).slice(2, 10)}`),
      ]));
    };
    ws.onmessage = () => {
      clearTimeout(timer);
      // PUBLISH retain QoS0
      ws.send(packet(0x31, [...str(topic), ...enc.encode(payload)]));
      setTimeout(() => {
        try { ws.close(); } catch (_) { /* ignore */ }
        resolve();
      }, 300);
    };
    ws.onerror = (e) => {
      clearTimeout(timer);
      reject(e);
    };
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: "supabase env missing" }, 500);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    return json({ ok: false, message: "请先登录再兑换" }, 401);
  }
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } =
    await userClient.auth.getUser();
  const user = userData?.user;
  if (userError || !user) {
    return json({ ok: false, message: "登录已过期，请重新登录" }, 401);
  }

  let body: { code?: string; coupleCode?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ ok: false, message: "请求格式不对" }, 400);
  }
  const code = (body.code ?? "").trim().toUpperCase();
  const coupleCode = (body.coupleCode ?? "").trim();
  if (!code) return json({ ok: false, message: "请输入兑换码" }, 400);
  if (!coupleCode) {
    return json({ ok: false, message: "请先绑定另一半再兑换" }, 400);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);

  // 封禁账号不能兑换 (表未建时查询报错则放行, 不挡正常兑换)
  const { data: ban } = await admin
    .from("account_bans")
    .select("user_id")
    .eq("user_id", user.id)
    .is("unbanned_at", null)
    .maybeSingle();
  if (ban) {
    return json({ ok: false, message: "账号已被封禁，可在 App 封禁页提交申诉" }, 403);
  }

  // 原子核销: 只有 used_at 为空且未过期才更新成功
  const now = new Date();
  const { data: redeemed, error: redeemError } = await admin
    .from("redeem_codes")
    .update({
      used_by: user.id,
      used_couple_code: coupleCode,
      used_at: now.toISOString(),
    })
    .eq("code", code)
    .is("used_at", null)
    .or(`expires_at.is.null,expires_at.gt.${now.toISOString()}`)
    .select("days, plan")
    .maybeSingle();
  if (redeemError) {
    console.error("redeem update failed", redeemError);
    return json({ ok: false, message: "兑换失败，稍后再试" }, 500);
  }
  if (!redeemed) {
    return json({ ok: false, message: "兑换码无效、已使用或已过期" });
  }

  const days = redeemed.days as number;
  const plan = redeemed.plan as string;

  // 开通/顺延: 从 max(现在, 现有到期) 往后加 days
  const { data: existing } = await admin
    .from("couple_members")
    .select("member_until")
    .eq("couple_code", coupleCode)
    .maybeSingle();
  const base = existing?.member_until &&
      new Date(existing.member_until) > now
    ? new Date(existing.member_until)
    : now;
  const memberUntil = new Date(base.getTime() + days * 86400_000);
  const { error: memberError } = await admin
    .from("couple_members")
    .upsert({
      couple_code: coupleCode,
      plan,
      member_until: memberUntil.toISOString(),
      updated_at: now.toISOString(),
    });
  if (memberError) {
    console.error("couple_members upsert failed", memberError);
    return json({ ok: false, message: "会员开通失败，请联系客服" }, 500);
  }

  // MQTT retain 同步给双方 (失败不挡开通, App 侧也会本地生效+转发)
  try {
    await mqttRetain(
      `xfk-couple-sync/${coupleCode}`,
      JSON.stringify({
        type: "member",
        plan,
        memberUntil: memberUntil.toISOString(),
        from: "redeem",
        ts: Date.now(),
      }),
    );
  } catch (e) {
    console.error("mqtt sync failed", e);
  }

  // 会员到账邮箱通知 (失败不挡兑换, 队列里下次触发重试)
  fetch(`${supabaseUrl}/functions/v1/member-email`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${serviceRoleKey}`,
      "Content-Type": "application/json",
    },
    body: "{}",
  }).catch(() => {});

  return json({
    ok: true,
    plan,
    days,
    memberUntil: memberUntil.toISOString(),
    message: `兑换成功，会员已开通 ${days} 天`,
  });
});
