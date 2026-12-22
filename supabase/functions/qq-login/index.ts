// Aimely QQ 登录 / 绑定
// 客户端拉起 QQ SDK 授权后带 openid+access_token 调用本函数:
// 1) 服务端调腾讯 graph.qq.com/oauth2.0/me 验 access_token 真伪,
//    校验返回 client_id == 本应用 AppID 且 openid 一致 (不信任客户端自报);
// 2) mode=bind: 必须带已登录用户 JWT, 把 QQ 绑到当前账号
//    (qq_bindings.openid/user_id 双唯一, 冲突明确报错, 防一人两号);
// 3) mode=status: 带 JWT 查当前账号是否已绑 QQ (只回 bound, 不回 openid);
// 4) mode=login: 已绑定 -> 给绑定账号发一次性登录令牌 (magiclink hashed_token,
//    客户端 verifyOTP 换 session); 未绑定 -> 自动建号 (合成邮箱, 不发邮件)
//    并绑定后同样发令牌。会员/积分/配对都在原账号上, 绑定不丢。
// APP Key 不参与本校验路径 (me 接口只需 access_token), 不进代码/日志;
// 如后续要换 unionid 等需密钥的接口, 走 Supabase Secret QQ_APP_KEY。
// 前置: 先执行 supabase/qq_login.sql 建表; 部署 --no-verify-jwt
// (login 模式未登录调用, bind 模式在函数内验 JWT)。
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

// 腾讯 me 接口返回 JSONP: callback( {"client_id":"...","openid":"..."} );
async function verifyQqToken(
  appId: string,
  openid: string,
  accessToken: string,
): Promise<boolean> {
  const url = "https://graph.qq.com/oauth2.0/me?access_token=" +
    encodeURIComponent(accessToken);
  const res = await fetch(url);
  if (!res.ok) return false;
  const text = await res.text();
  const m = text.match(/\{[\s\S]*\}/);
  if (!m) return false;
  let data: { client_id?: string; openid?: string; error?: number };
  try {
    data = JSON.parse(m[0]);
  } catch (_) {
    return false;
  }
  return !data.error && data.client_id === appId && data.openid === openid;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ ok: false, message: "method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const qqAppId = Deno.env.get("QQ_APP_ID") ?? "1906777899";
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ ok: false, message: "服务未配置好，稍后再试" }, 500);
  }

  let body: { openid?: string; accessToken?: string; mode?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ ok: false, message: "请求格式不对" }, 400);
  }
  const openid = (body.openid ?? "").trim();
  const accessToken = (body.accessToken ?? "").trim();
  const mode = body.mode === "bind"
    ? "bind"
    : body.mode === "status"
    ? "status"
    : "login";
  // status 模式不需要 QQ 授权信息, 只验登录 JWT 查绑定表
  if (mode === "status") {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return json({ ok: false, message: "请先登录" }, 401);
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
    const admin = createClient(supabaseUrl, serviceRoleKey);
    const { data: binding, error: bindingError } = await admin
      .from("qq_bindings")
      .select("user_id")
      .eq("user_id", user.id)
      .maybeSingle();
    if (bindingError) {
      console.error("qq status lookup failed", bindingError.code);
      return json({ ok: false, message: "绑定状态查询失败" }, 500);
    }
    return json({ ok: true, bound: !!binding });
  }
  if (!openid || !accessToken) {
    return json({ ok: false, message: "QQ 授权信息不完整" }, 400);
  }

  // 1) 腾讯侧验真伪 (失败不区分原因, 不给伪造者探路)
  let verified = false;
  try {
    verified = await verifyQqToken(qqAppId, openid, accessToken);
  } catch (e) {
    console.error("qq verify fetch failed", e);
  }
  if (!verified) {
    return json({ ok: false, message: "QQ 授权校验没通过，请重新授权" }, 401);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);

  // 封禁检查 (表未建时放行, 与 redeem-code 同口径)
  async function banned(userId: string): Promise<boolean> {
    const { data } = await admin
      .from("account_bans")
      .select("user_id")
      .eq("user_id", userId)
      .is("unbanned_at", null)
      .maybeSingle();
    return !!data;
  }

  // 2) 绑定模式: 当前登录账号绑 QQ
  if (mode === "bind") {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return json({ ok: false, message: "请先登录再绑定 QQ" }, 401);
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
    const { data: byOpenid, error: byOpenidError } = await admin
      .from("qq_bindings")
      .select("user_id")
      .eq("openid", openid)
      .maybeSingle();
    if (byOpenidError) {
      console.error("qq bind lookup failed", byOpenidError.code);
      return json({ ok: false, message: "绑定服务异常，请稍后再试" }, 500);
    }
    if (byOpenid) {
      if (byOpenid.user_id === user.id) {
        return json({ ok: true, message: "这个 QQ 已经绑在你的账号上了" });
      }
      // 对方是 QQ 首登自动建的空号 (合成邮箱、无配对、无会员发放) 时,
      // 把绑定迁移到当前老账号并删空号, 解决先点一键登录占位绑不上老号。
      const { data: other } = await admin.auth.admin.getUserById(
        byOpenid.user_id as string,
      );
      const otherEmail = other?.user?.email ?? "";
      if (otherEmail.endsWith("@qq.aimely.local")) {
        const { data: couple } = await admin
          .from("couple_members")
          .select("user_id")
          .eq("user_id", byOpenid.user_id)
          .maybeSingle();
        const { data: grant } = await admin
          .from("direct_member_grants")
          .select("user_id")
          .eq("user_id", byOpenid.user_id)
          .maybeSingle();
        if (!couple && !grant) {
          const { error: moveError } = await admin
            .from("qq_bindings")
            .update({ user_id: user.id })
            .eq("openid", openid);
          if (!moveError) {
            await admin.auth.admin.deleteUser(byOpenid.user_id as string)
              .catch(() => {});
            return json({
              ok: true,
              message: "QQ 已从临时账号迁移绑定到你的账号，以后可一键登录",
            });
          }
          console.error("qq bind migrate failed", moveError.code);
        }
      }
      return json({
        ok: false,
        message:
          "这个 QQ 已绑定另一个 Aimely 账号。请先退出，用 QQ 一键登录进那个账号，或联系客服解绑后再绑",
      }, 409);
    }
    const { data: byUser, error: byUserError } = await admin
      .from("qq_bindings")
      .select("openid")
      .eq("user_id", user.id)
      .maybeSingle();
    if (byUserError) {
      console.error("qq bind lookup failed", byUserError.code);
      return json({ ok: false, message: "绑定服务异常，请稍后再试" }, 500);
    }
    if (byUser) {
      return json({ ok: false, message: "你的账号已绑定另一个 QQ" }, 409);
    }
    const { error: insertError } = await admin
      .from("qq_bindings")
      .insert({ openid, user_id: user.id });
    if (insertError) {
      console.error("qq bind insert failed", insertError.code);
      // 只有唯一约束冲突才是真冲突, 其余 (如表权限) 如实报服务异常
      return insertError.code === "23505"
        ? json({
          ok: false,
          message: "这个 QQ 已绑定其他 Aimely 账号，或你的账号已绑定另一个 QQ",
        }, 409)
        : json({ ok: false, message: "绑定服务异常，请稍后再试" }, 500);
    }
    return json({ ok: true, message: "QQ 绑定成功，以后可一键登录" });
  }

  // 3) 登录模式: 查绑定, 没有就自动建号
  let userId = "";
  let isNew = false;
  const { data: binding, error: bindingError } = await admin
    .from("qq_bindings")
    .select("user_id")
    .eq("openid", openid)
    .maybeSingle();
  if (bindingError) {
    console.error("qq login lookup failed", bindingError.code);
    return json({ ok: false, message: "QQ 登录服务异常，请稍后再试" }, 500);
  }
  if (binding) {
    userId = binding.user_id as string;
  } else {
    // 合成邮箱只作账号标识, 不发邮件; openid 不进邮箱明文用哈希段
    const digest = await crypto.subtle.digest(
      "SHA-256",
      new TextEncoder().encode(openid),
    );
    const hex = [...new Uint8Array(digest)]
      .map((b) => b.toString(16).padStart(2, "0"))
      .join("")
      .slice(0, 24);
    const email = `qq_${hex}@qq.aimely.local`;
    const { data: created, error: createError } =
      await admin.auth.admin.createUser({
        email,
        email_confirm: true,
        user_metadata: { loginProvider: "qq" },
      });
    if (createError || !created?.user) {
      console.error("qq create user failed", createError?.message);
      return json({ ok: false, message: "QQ 建号失败，稍后再试" }, 500);
    }
    userId = created.user.id;
    const { error: insertError } = await admin
      .from("qq_bindings")
      .insert({ openid, user_id: userId });
    if (insertError) {
      console.error("qq login bind insert failed", insertError.code);
      // 只有唯一约束冲突才是并发首登: 删刚建空号改登已有账号;
      // 其余错误 (如表权限) 删空号后如实报服务异常, 不误报冲突。
      await admin.auth.admin.deleteUser(userId).catch(() => {});
      if (insertError.code !== "23505") {
        return json({ ok: false, message: "QQ 登录服务异常，请稍后再试" }, 500);
      }
      const { data: again } = await admin
        .from("qq_bindings")
        .select("user_id")
        .eq("openid", openid)
        .maybeSingle();
      if (!again) {
        return json({ ok: false, message: "QQ 登录服务异常，请稍后再试" }, 500);
      }
      userId = again.user_id as string;
    } else {
      isNew = true;
    }
  }

  if (await banned(userId)) {
    return json({ ok: false, message: "账号已被封禁，可在 App 封禁页提交申诉" }, 403);
  }

  // 发一次性登录令牌给客户端换 session (不下发 openid)
  const { data: target, error: targetError } =
    await admin.auth.admin.getUserById(userId);
  const email = target?.user?.email ?? "";
  if (targetError || !email) {
    return json({ ok: false, message: "账号状态异常，请联系客服" }, 500);
  }
  const { data: link, error: linkError } =
    await admin.auth.admin.generateLink({ type: "magiclink", email });
  const tokenHash = link?.properties?.hashed_token ?? "";
  if (linkError || !tokenHash) {
    console.error("qq generate link failed", linkError?.message);
    return json({ ok: false, message: "QQ 登录令牌生成失败，稍后再试" }, 500);
  }
  return json({
    ok: true,
    tokenHash,
    isNew,
    message: isNew ? "QQ 注册成功，欢迎来到 Aimely" : "QQ 登录成功",
  });
});
