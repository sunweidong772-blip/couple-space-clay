// Aimely Plus 到账邮箱通知
// couple_members 触发器把每次开通/顺延入队 member_email_outbox
// (见 supabase/member_email.sql), 本函数负责发送:
// - service_role 调用 (支付回调/兑换码函数内部触发): 发送全部待发
// - 管理员 JWT (后台直送后触发): 发送全部待发 + 未绑定直送的送达通知
// - 普通用户 JWT (App 积分兑换/抽奖后触发): 只发送自己情侣码的待发
// 收件人是情侣双方的注册邮箱, 双人生效两边都收到。
// SMTP 复用欢迎邮件的 secrets: SMTP_USER / SMTP_PASS (可选 HOST/PORT/FROM)。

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

const PLAN_NAME: Record<string, string> = {
  month: "Aimely 初心月",
  quarter: "Aimely 心动季",
  year: "Aimely 四季",
  trial: "Aimely 体验1天",
};

function fmtDate(iso: string): string {
  const d = new Date(new Date(iso).getTime() + 8 * 3600_000);
  return `${d.getUTCFullYear()}年${d.getUTCMonth() + 1}月${d.getUTCDate()}日`;
}

function mailContent(plan: string, days: number, until: string | null) {
  // 体验档开通时 couple_members.plan 保留原最高档(如四季), 入队 plan 会误报; 1天到账一律体验1天
  const name = days === 1 ? PLAN_NAME.trial : (PLAN_NAME[plan] ?? "Aimely Plus");
  const subject = until
    ? "💌 Aimely Plus 已到账，你们两个人都生效啦"
    : "💌 Aimely Plus 已送达，绑定另一半后生效";
  const lines = until
    ? [
      `你们的 ${name} 已经开通啦，本次到账 ${days} 天。`,
      `会员有效期至 ${fmtDate(until)}，两个人一起生效，不用各自再开。`,
      "补签免费、打卡积分双倍、近 7 天轨迹回放、专属主题和相框都解锁啦。",
    ]
    : [
      `有人为你送上了 ${name}（${days} 天）。`,
      "你还没绑定另一半，绑定成功后会员会自动开通，两个人一起生效。",
      "打开 Aimely，进「双人绑定」输入 Ta 的情侣码就可以啦。",
    ];
  const text = `${lines.join("\n\n")}\n\n有问题加官方 QQ 群 1109731425。\n愿你们的每一天，都有人惦记。\n—— Aimely 小方块团队`;
  const html = `<!doctype html>
<html lang="zh-CN">
<body style="margin:0;padding:24px;background:#FFF6F8;font-family:-apple-system,'PingFang SC','Microsoft YaHei',sans-serif;color:#4A2B3A;">
<div style="max-width:520px;margin:0 auto;background:#FFFFFF;border:3px solid #4A2B3A;border-radius:28px;padding:32px 28px;">
<div style="font-size:30px;font-weight:900;letter-spacing:1px;">Aimely <span style="color:#FF6B9D;">💌</span></div>
<h1 style="font-size:22px;margin:18px 0 10px;">Aimely Plus ${until ? "已到账" : "已送达"}～</h1>
<div style="background:#FFE3EC;border-radius:20px;padding:18px 20px;margin:18px 0;line-height:1.9;">
<b style="font-size:17px;">${name} · ${days} 天</b><br>
${until ? `有效期至 <b>${fmtDate(until)}</b>，两个人一起生效。` : "绑定另一半后自动开通，两个人一起生效。"}
</div>
${lines.slice(2).map((l) => `<p style="line-height:1.8;margin:0 0 14px;">${l}</p>`).join("")}
<p style="line-height:1.8;margin:18px 0 0;">有问题加官方 QQ 群 <b>1109731425</b>。<br>愿你们的每一天，都有人惦记。<br>—— Aimely 小方块团队</p>
</div>
</body>
</html>`;
  return { subject, text, html };
}

// 退订邮件文案东东定版(2026-12-22), 勿改措辞
function refundMailContent(plan: string, amountFen: number, days: number) {
  const planName = (PLAN_NAME[plan] ?? "Aimely Plus").replace(/^Aimely\s+/, "");
  const yuan = (amountFen / 100).toFixed(2).replace(/\.?0+$/, "") || "0";
  const subject = "Aimely Plus 退订成功，权益已回收";
  const body = `你已成功退订 Aimely Plus（${planName}），退款（${yuan}）元已原路退回，请注意查收。系统已回收相应会员天数（${days}）天和对应权益。感谢您的选择！`;
  const text = body;
  const html = `<!doctype html>
<html lang="zh-CN">
<body style="margin:0;padding:24px;background:#FFF6F8;font-family:-apple-system,'PingFang SC','Microsoft YaHei',sans-serif;color:#4A2B3A;">
<div style="max-width:520px;margin:0 auto;background:#FFFFFF;border:3px solid #4A2B3A;border-radius:28px;padding:32px 28px;">
<div style="font-size:30px;font-weight:900;letter-spacing:1px;">Aimely <span style="color:#FF6B9D;">💌</span></div>
<p style="line-height:1.9;margin:18px 0 0;">${body}</p>
</div>
</body>
</html>`;
  return { subject, text, html };
}

// ---------- RFC 2047 encoded-word（同 welcome-email） ----------
function encodeHeaderText(text: string): string {
  if (/^[\x20-\x7E]*$/.test(text)) return text;
  const enc = new TextEncoder();
  const words: string[] = [];
  let chunk = "";
  let chunkBytes = 0;
  for (const ch of text) {
    const n = enc.encode(ch).length;
    if (chunkBytes + n > 45 && chunk) {
      words.push(chunk);
      chunk = "";
      chunkBytes = 0;
    }
    chunk += ch;
    chunkBytes += n;
  }
  if (chunk) words.push(chunk);
  return words
    .map((w) => {
      const bytes = enc.encode(w);
      let bin = "";
      for (const b of bytes) bin += String.fromCharCode(b);
      return `=?UTF-8?B?${btoa(bin)}?=`;
    })
    .join("\r\n ");
}

function base64Wrap(text: string): string {
  const bytes = new TextEncoder().encode(text);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/(.{76})/g, "$1\r\n");
}

// ---------- 最小 SMTP 客户端（465 TLS / AUTH LOGIN，同 welcome-email） ----------
async function sendMail(opts: {
  host: string;
  port: number;
  user: string;
  pass: string;
  from: string;
  fromName: string;
  to: string;
  subject: string;
  text: string;
  html: string;
}): Promise<void> {
  const boundary = `aimely-${crypto.randomUUID()}`;
  const message = [
    `From: ${encodeHeaderText(opts.fromName)} <${opts.from}>`,
    `To: <${opts.to}>`,
    `Subject: ${encodeHeaderText(opts.subject)}`,
    `Date: ${new Date().toUTCString()}`,
    `Message-ID: <${crypto.randomUUID()}@aimely>`,
    "MIME-Version: 1.0",
    `Content-Type: multipart/alternative; boundary="${boundary}"`,
    "",
    `--${boundary}`,
    'Content-Type: text/plain; charset="utf-8"',
    "Content-Transfer-Encoding: base64",
    "",
    base64Wrap(opts.text),
    `--${boundary}`,
    'Content-Type: text/html; charset="utf-8"',
    "Content-Transfer-Encoding: base64",
    "",
    base64Wrap(opts.html),
    `--${boundary}--`,
    "",
  ].join("\r\n");

  const conn = await Deno.connectTls({ hostname: opts.host, port: opts.port });
  const reader = conn.readable.getReader();
  const writer = conn.writable.getWriter();
  const enc = new TextEncoder();
  const dec = new TextDecoder();
  let buf = "";

  async function readReply(): Promise<number> {
    while (true) {
      const lines = buf.split("\r\n");
      for (let i = 0; i < lines.length - 1; i++) {
        const m = lines[i].match(/^(\d{3})([ -])/);
        if (m && m[2] === " ") {
          buf = lines.slice(i + 1).join("\r\n");
          return Number(m[1]);
        }
      }
      const { value, done } = await reader.read();
      if (done) throw new Error("smtp connection closed");
      buf += dec.decode(value, { stream: true });
    }
  }
  async function cmd(line: string, expect: number): Promise<void> {
    await writer.write(enc.encode(line + "\r\n"));
    const code = await readReply();
    if (code !== expect) throw new Error(`smtp ${line.split(" ")[0]} -> ${code}`);
  }

  try {
    if ((await readReply()) !== 220) throw new Error("smtp greeting");
    await cmd("EHLO aimely", 250);
    await cmd("AUTH LOGIN", 334);
    await cmd(btoa(opts.user), 334);
    await cmd(btoa(opts.pass), 235);
    await cmd(`MAIL FROM:<${opts.from}>`, 250);
    await cmd(`RCPT TO:<${opts.to}>`, 250);
    await cmd("DATA", 354);
    const stuffed = message.replace(/^\./gm, "..");
    await writer.write(enc.encode(stuffed + "\r\n.\r\n"));
    if ((await readReply()) !== 250) throw new Error("smtp data rejected");
    await cmd("QUIT", 221).catch(() => {});
  } finally {
    try { writer.releaseLock(); } catch (_) { /* ignore */ }
    try { reader.releaseLock(); } catch (_) { /* ignore */ }
    try { conn.close(); } catch (_) { /* ignore */ }
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const smtpUser = Deno.env.get("SMTP_USER") ?? "";
  const smtpPass = Deno.env.get("SMTP_PASS") ??
    Deno.env.get("SMTP_PASSWORD") ?? "";
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: "supabase env missing" }, 500);
  }
  if (!smtpUser || !smtpPass) {
    return json({ error: "smtp env missing: set SMTP_USER / SMTP_PASS" }, 500);
  }
  const smtp = {
    host: Deno.env.get("SMTP_HOST") ?? "smtp.qq.com",
    port: Number(Deno.env.get("SMTP_PORT") ?? "465"),
    user: smtpUser,
    pass: smtpPass,
    from: Deno.env.get("SMTP_FROM") ?? smtpUser,
    fromName: Deno.env.get("SMTP_FROM_NAME") ?? "Aimely",
  };

  const admin = createClient(supabaseUrl, serviceRoleKey);
  // 后台直送/补天数传目标, 只发这一封并把真实结果返回后台, 不再 ok=true 假报
  let targetCode = "";
  let targetEmail = "";
  try {
    const body = await req.json().catch(() => ({}));
    targetCode = String(body?.coupleCode ?? "").trim();
    targetEmail = String(body?.email ?? "").trim().toLowerCase();
  } catch (_) {}
  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "");

  // 权限范围: service_role / 管理员 = 全部; 普通用户 = 只发自己情侣码的
  let scopeCodes: string[] | null = null; // null = 全部
  let isService = token === serviceRoleKey;
  if (!isService && token.split(".").length === 3) {
    try {
      const payload = JSON.parse(atob(token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));
      isService = payload.role === "service_role";
    } catch (_) {}
  }
  if (!isService) {
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: userData, error: userError } = await userClient.auth
      .getUser();
    const user = userData?.user;
    if (userError || !user?.email) return json({ error: "invalid session" }, 401);
    const { data: adm, error: admErr } = await admin
      .from("admins")
      .select("email")
      .ilike("email", user.email)
      .maybeSingle();
    if (admErr) {
      console.error("admin check failed", admErr);
      return json({ ok: false, sent: 0, failed: 1, error: "管理员校验失败：" + admErr.message }, 500);
    }
    if (!adm) {
      const { data: pairs } = await admin
        .from("pair_codes")
        .select("code")
        .or(`user_id.eq.${user.id},bound_user_id.eq.${user.id}`);
      scopeCodes = (pairs ?? []).map((p) => p.code as string);
      if (!scopeCodes.length) return json({ ok: false, sent: 0, failed: 0, error: "当前账号没有可发送的到账邮件" });
    }
  }

  let sent = 0;
  let failed = 0;
  const errors: string[] = [];

  // 1) 已生效开通的到账通知 (双方邮箱)
  let q = admin
    .from("member_email_outbox")
    .select("id, couple_code, plan, days_added, member_until, attempts")
    .is("sent_at", null)
    .lt("attempts", 5)
    .order("created_at", { ascending: true })
    .limit(20);
  if (scopeCodes) q = q.in("couple_code", scopeCodes);
  if (targetCode && scopeCodes === null) q = q.eq("couple_code", targetCode);
  const { data: rows, error: rowsError } = await q;
  if (rowsError) {
    console.error("outbox query failed", rowsError);
    return json({ error: "outbox query failed" }, 500);
  }

  for (const row of rows ?? []) {
    // 先占位防并发重复发, 失败再释放
    const { data: claimed } = await admin
      .from("member_email_outbox")
      .update({
        sent_at: new Date().toISOString(),
        attempts: (row.attempts as number) + 1,
      })
      .eq("id", row.id)
      .is("sent_at", null)
      .select("id")
      .maybeSingle();
    if (!claimed) continue;

    try {
      const { data: recips, error: recipErr } = await admin.rpc("member_recipients", {
        p_code: row.couple_code,
      });
      const emails: string[] = Array.isArray(recips) ? recips : [];
      if (!emails.length) throw new Error("no recipient: " + (recipErr?.message ?? JSON.stringify(recips)));
      const content = mailContent(
        row.plan as string,
        row.days_added as number,
        row.member_until as string,
      );
      for (const to of [...new Set(emails)]) {
        await sendMail({ ...smtp, to, ...content });
        sent++;
      }
    } catch (e) {
      failed++;
      errors.push(String(e).slice(0, 200));
      console.error("member email failed", row.id, e);
      await admin
        .from("member_email_outbox")
        .update({ sent_at: null, last_error: String(e).slice(0, 200) })
        .eq("id", row.id);
    }
  }

  // 1b) 退订邮件 (refund_records 触发器入队, 双方邮箱)
  {
    let rq = admin
      .from("refund_email_outbox")
      .select("id, couple_code, plan, amount_fen, days_revoked, attempts")
      .is("sent_at", null)
      .lt("attempts", 5)
      .order("created_at", { ascending: true })
      .limit(20);
    if (scopeCodes) rq = rq.in("couple_code", scopeCodes);
    if (targetCode && scopeCodes === null) rq = rq.eq("couple_code", targetCode);
    const { data: rrows, error: rerr } = await rq;
    if (rerr) { failed++; errors.push("refund outbox: " + rerr.message); }
    for (const row of rrows ?? []) {
      const { data: claimed } = await admin
        .from("refund_email_outbox")
        .update({ sent_at: new Date().toISOString(), attempts: (row.attempts as number) + 1 })
        .eq("id", row.id).is("sent_at", null).select("id").maybeSingle();
      if (!claimed) continue;
      try {
        const { data: recips, error: recipErr } = await admin.rpc("member_recipients", { p_code: row.couple_code });
        const emails: string[] = Array.isArray(recips) ? recips : [];
        if (!emails.length) throw new Error("no recipient: " + (recipErr?.message ?? JSON.stringify(recips)));
        const content = refundMailContent(row.plan as string, row.amount_fen as number, row.days_revoked as number);
        for (const to of [...new Set(emails)]) { await sendMail({ ...smtp, to, ...content }); sent++; }
      } catch (e) {
        failed++; errors.push(String(e).slice(0, 200));
        await admin.from("refund_email_outbox")
          .update({ sent_at: null, last_error: String(e).slice(0, 200) }).eq("id", row.id);
      }
    }
  }

  // 2) 后台直送未绑定: 送达通知 (绑定生效后还会有一封到账通知)
  if (scopeCodes === null) {
    let gq = admin
      .from("direct_member_grants")
      .select("id, email, plan, days")
      .is("applied_at", null)
      .is("notified_at", null)
      .limit(20);
    if (targetEmail) gq = gq.ilike("email", targetEmail);
    const { data: grants, error: grantsErr } = await gq;
    if (grantsErr) { failed++; errors.push(grantsErr.message); }
    for (const g of grants ?? []) {
      const { data: claimed } = await admin
        .from("direct_member_grants")
        .update({ notified_at: new Date().toISOString() })
        .eq("id", g.id)
        .is("notified_at", null)
        .select("id")
        .maybeSingle();
      if (!claimed) continue;
      try {
        const content = mailContent(g.plan as string, g.days as number, null);
        await sendMail({ ...smtp, to: g.email as string, ...content });
        sent++;
      } catch (e) {
        failed++;
        errors.push(String(e).slice(0, 200));
        console.error("grant email failed", g.id, e);
        await admin
          .from("direct_member_grants")
          .update({ notified_at: null })
          .eq("id", g.id);
      }
    }
  }

  // ok 只代表真发成功: 一封没发或有失败都不许后台显示"已发送"
  return json({ ok: sent > 0 && failed === 0, sent, failed, errors });
});
