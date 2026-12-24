// Aimely 封禁通知 / 申诉结果邮件
// account_bans / ban_appeals 触发器入队 ban_email_outbox (见 supabase/ban_email.sql),
// 本函数负责发送。触发方: 管理员后台封禁/申诉处理后、客服控制台封禁/解封/申诉
// 处理后 (studio-support 内部触发)、被封用户打开 App 封禁页时兜底触发 (只发自己那封)。
// 真邮箱才入队 (QQ 合成邮箱触发器已跳过)。SMTP 复用欢迎邮件 secrets。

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

function fmtTime(iso: string): string {
  const d = new Date(new Date(iso).getTime() + 8 * 3600_000);
  const p = (n: number) => String(n).padStart(2, "0");
  return `${d.getUTCFullYear()}年${d.getUTCMonth() + 1}月${d.getUTCDate()}日 ${p(d.getUTCHours())}:${p(d.getUTCMinutes())}`;
}

function esc(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

const APPEAL_HOW = [
  "申诉方法：在 Aimely App 打开后会显示封禁页，在封禁页写清情况提交申诉，管理员审核后结果会显示在封禁页，也会发邮件通知你。",
  "也可以发邮件申诉：写信到客服邮箱 2991792152@qq.com，标题注明「账号申诉」，正文写清你的注册邮箱和申诉情况。",
  "有问题加官方 QQ 群 1109731425。",
];

function mailContent(kind: string, reason: string, reviewNote: string, eventAt: string) {
  let subject: string;
  let title: string;
  let lines: string[];
  if (kind === "banned") {
    subject = "Aimely 账号已被封禁，可提交申诉";
    title = "账号已被封禁";
    lines = [
      "你的 Aimely 账号已被管理员封禁，暂时不能使用 Aimely，情侣绑定已自动解除（解封后不会自动恢复，需重新配对）。",
      `封禁时间：${fmtTime(eventAt)}`,
      ...(reason ? [`封禁原因：${reason}`] : []),
      "如认为封禁有误，可以提交申诉：",
      ...APPEAL_HOW,
    ];
  } else if (kind === "appeal_approved") {
    subject = "Aimely 申诉已通过，账号已解封";
    title = "申诉已通过，已解封";
    lines = [
      "你的申诉已通过，账号已经解封，打开 Aimely 刷新状态即可恢复使用。",
      `处理时间：${fmtTime(eventAt)}`,
      ...(reviewNote ? [`处理备注：${reviewNote}`] : []),
      "提醒：封禁时情侣绑定已自动解除，解封后不会自动恢复，需要和另一半重新配对。",
      "有问题加官方 QQ 群 1109731425。",
    ];
  } else {
    subject = "Aimely 申诉未通过";
    title = "申诉未通过";
    lines = [
      "很抱歉，你的申诉未通过，账号仍在封禁中。",
      `处理时间：${fmtTime(eventAt)}`,
      ...(reviewNote ? [`未通过原因：${reviewNote}`] : []),
      "可以补充说明后重新提交申诉（驳回后 1 小时可再次提交）：",
      ...APPEAL_HOW,
    ];
  }
  const text = `${lines.join("\n\n")}\n\n—— Aimely 小方块团队`;
  const html = `<!doctype html>
<html lang="zh-CN">
<body style="margin:0;padding:24px;background:#FFF6F8;font-family:-apple-system,'PingFang SC','Microsoft YaHei',sans-serif;color:#4A2B3A;">
<div style="max-width:520px;margin:0 auto;background:#FFFFFF;border:3px solid #4A2B3A;border-radius:28px;padding:32px 28px;">
<div style="font-size:30px;font-weight:900;letter-spacing:1px;">Aimely <span style="color:#FF6B9D;">💌</span></div>
<h1 style="font-size:22px;margin:18px 0 10px;">${title}</h1>
${lines.map((l) => `<p style="line-height:1.8;margin:0 0 12px;">${esc(l)}</p>`).join("")}
<p style="line-height:1.8;margin:18px 0 0;">—— Aimely 小方块团队</p>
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
  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "");

  // 权限范围: service_role / 管理员 = 全部待发; 普通用户 (被封者兜底触发)
  // = 只发收件地址是自己邮箱的, 防拿别人封禁邮件当骚扰工具
  let scopeEmail: string | null = null; // null = 全部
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
    const { data: userData, error: userError } = await userClient.auth.getUser();
    const user = userData?.user;
    if (userError || !user?.email) return json({ error: "invalid session" }, 401);
    const { data: adm, error: admErr } = await admin
      .from("admins").select("email").ilike("email", user.email).maybeSingle();
    if (admErr) return json({ ok: false, sent: 0, failed: 1, error: "管理员校验失败：" + admErr.message }, 500);
    if (!adm) scopeEmail = user.email.toLowerCase();
  }

  let sent = 0;
  let failed = 0;
  const errors: string[] = [];

  let q = admin
    .from("ban_email_outbox")
    .select("id, kind, email, reason, review_note, event_at, attempts")
    .is("sent_at", null)
    .lt("attempts", 5)
    .order("created_at", { ascending: true })
    .limit(20);
  if (scopeEmail) q = q.eq("email", scopeEmail);
  const { data: rows, error: rowsError } = await q;
  if (rowsError) {
    console.error("ban outbox query failed", rowsError);
    return json({ error: "outbox query failed" }, 500);
  }

  for (const row of rows ?? []) {
    // 先占位防并发重复发, 失败再释放 (同 member-email)
    const { data: claimed } = await admin
      .from("ban_email_outbox")
      .update({ sent_at: new Date().toISOString(), attempts: (row.attempts as number) + 1 })
      .eq("id", row.id).is("sent_at", null).select("id").maybeSingle();
    if (!claimed) continue;
    try {
      const content = mailContent(
        row.kind as string,
        (row.reason as string) ?? "",
        (row.review_note as string) ?? "",
        row.event_at as string,
      );
      await sendMail({ ...smtp, to: row.email as string, ...content });
      sent++;
    } catch (e) {
      failed++;
      errors.push(String(e).slice(0, 200));
      console.error("ban email failed", row.id, e);
      await admin.from("ban_email_outbox")
        .update({ sent_at: null, last_error: String(e).slice(0, 200) })
        .eq("id", row.id);
    }
  }

  return json({ ok: failed === 0, sent, failed, errors });
});
