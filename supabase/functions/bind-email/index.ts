// Aimely QQ 登录账号绑定真邮箱
// QQ 首登自动建号的邮箱是合成的 qq_*@qq.aimely.local, 收不到任何邮件
// (欢迎邮件/会员到账/内测发放都对不上)。本函数让这类账号绑一个真邮箱:
//   mode=send   带 JWT, 校验当前账号确为合成邮箱、目标邮箱未被占用,
//               生成 6 位验证码发到目标邮箱 (复用欢迎邮件的 SMTP secrets);
//   mode=verify 带 JWT + 验证码, 校验通过后用 admin API 把账号邮箱
//               直接改为真邮箱 (email_confirm=true)。
// 为什么不用 Supabase 原生 updateUser(email): 原生换邮箱要往旧邮箱发
// 确认信 (secure email change), 旧邮箱是合成的永远确认不了, 会卡死。
// 验证码状态存 app_metadata.bindEmail (用户自己改不了): 只存哈希、
// 10 分钟过期、最多试 5 次、60 秒内不重发。绑定不改 user_id,
// 情侣码/会员/积分/QQ 绑定 (qq_bindings 按 user_id) 全部不受影响,
// 之后 QQ 一键登录照常 (qq-login 按 user_id 查号再取当前邮箱发令牌)。
// 目标邮箱已被占用时明确报错并指引: 先退出用该邮箱登录, 再在账号页
// 绑定 QQ (qq-login 的迁移逻辑会把 QQ 从合成邮箱空号迁过去)。
// 部署: supabase functions deploy bind-email --no-verify-jwt
// (函数内自验 JWT, 与 qq-login/welcome-email 同口径)
// 环境变量: SMTP_USER / SMTP_PASS (同 welcome-email), 平台自动注入
// SUPABASE_URL / SUPABASE_ANON_KEY / SUPABASE_SERVICE_ROLE_KEY。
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

const FAKE_SUFFIX = "@qq.aimely.local";
const CODE_TTL_MS = 10 * 60 * 1000;
const RESEND_GAP_MS = 60 * 1000;
const MAX_ATTEMPTS = 5;

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text),
  );
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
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
  textBody: string;
  htmlBody: string;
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
    base64Wrap(opts.textBody),
    `--${boundary}`,
    'Content-Type: text/html; charset="utf-8"',
    "Content-Transfer-Encoding: base64",
    "",
    base64Wrap(opts.htmlBody),
    `--${boundary}--`,
    "",
  ].join("\r\n");

  const conn = await Deno.connectTls({
    hostname: opts.host,
    port: opts.port,
  });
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
    try {
      writer.releaseLock();
    } catch (_) { /* ignore */ }
    try {
      reader.releaseLock();
    } catch (_) { /* ignore */ }
    try {
      conn.close();
    } catch (_) { /* ignore */ }
  }
}

type BindState = {
  email: string;
  hash: string;
  exp: number;
  sentAt: number;
  attempts: number;
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ ok: false, message: "method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const smtpUser = Deno.env.get("SMTP_USER") ?? "";
  const smtpPass = Deno.env.get("SMTP_PASS") ??
    Deno.env.get("SMTP_PASSWORD") ?? "";
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ ok: false, message: "服务未配置好，稍后再试" }, 500);
  }

  // 必须带已登录用户 JWT; 绑定对象只认 JWT 对应账号, 不信任请求体报的 id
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
  const currentEmail = (user.email ?? "").toLowerCase();
  if (!currentEmail.endsWith(FAKE_SUFFIX)) {
    return json({
      ok: false,
      message: "你的账号已经有邮箱了，不用再绑定",
      alreadyBound: true,
      email: user.email ?? "",
    }, 409);
  }

  let body: { mode?: string; email?: string; code?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ ok: false, message: "请求格式不对" }, 400);
  }
  const mode = body.mode === "verify" ? "verify" : "send";
  const admin = createClient(supabaseUrl, serviceRoleKey);
  const appMeta = (user.app_metadata ?? {}) as Record<string, unknown>;
  const state = appMeta.bindEmail as BindState | undefined;

  async function saveState(next: BindState | null): Promise<boolean> {
    const { error } = await admin.auth.admin.updateUserById(user.id, {
      app_metadata: { ...appMeta, bindEmail: next },
    });
    if (error) console.error("bind-email save state failed", error.message);
    return !error;
  }

  if (mode === "send") {
    if (!smtpUser || !smtpPass) {
      return json({ ok: false, message: "邮件服务未配置好，稍后再试" }, 500);
    }
    const email = (body.email ?? "").trim().toLowerCase();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      email.endsWith(FAKE_SUFFIX)) {
      return json({ ok: false, message: "先填对邮箱" }, 400);
    }
    const now = Date.now();
    if (state && now - state.sentAt < RESEND_GAP_MS) {
      const wait = Math.ceil((RESEND_GAP_MS - (now - state.sentAt)) / 1000);
      return json({
        ok: false,
        message: `发太频繁，${wait} 秒后再试`,
        retryAfter: wait,
      }, 429);
    }
    // 占用检查: 已有账号的邮箱不能绑过来 (会撞唯一约束, 也防抢注他人账号)
    const { data: registered, error: rpcError } = await admin.rpc(
      "email_registered",
      { p_email: email },
    );
    if (rpcError) {
      console.error("bind-email email_registered failed", rpcError.code);
      return json({ ok: false, message: "绑定服务异常，请稍后再试" }, 500);
    }
    if (registered === true) {
      return json({
        ok: false,
        message:
          "这个邮箱已经注册过 Aimely 了。请先退出，用这个邮箱登录，再在账号页绑定 QQ，会员和打卡不丢",
        emailTaken: true,
      }, 409);
    }
    const code = String(
      crypto.getRandomValues(new Uint32Array(1))[0] % 1000000,
    ).padStart(6, "0");
    const next: BindState = {
      email,
      hash: await sha256Hex(`${user.id}:${email}:${code}`),
      exp: now + CODE_TTL_MS,
      sentAt: now,
      attempts: 0,
    };
    if (!await saveState(next)) {
      return json({ ok: false, message: "绑定服务异常，请稍后再试" }, 500);
    }
    try {
      await sendMail({
        host: Deno.env.get("SMTP_HOST") ?? "smtp.qq.com",
        port: Number(Deno.env.get("SMTP_PORT") ?? "465"),
        user: smtpUser,
        pass: smtpPass,
        from: Deno.env.get("SMTP_FROM") ?? smtpUser,
        fromName: Deno.env.get("SMTP_FROM_NAME") ?? "Aimely",
        to: email,
        subject: "Aimely 绑定邮箱验证码 💌",
        textBody:
          `你正在把这个邮箱绑定到 Aimely 的 QQ 登录账号。\n\n验证码：${code}\n\n10 分钟内有效。绑定后，欢迎邮件、会员到账和内测发放都能发到这个邮箱，QQ 一键登录照常能用。\n\n不是你本人操作就忽略这封邮件。\n—— Aimely 小方块团队`,
        htmlBody: `<!doctype html>
<html lang="zh-CN">
<body style="margin:0;padding:24px;background:#FFF6F8;font-family:-apple-system,'PingFang SC','Microsoft YaHei',sans-serif;color:#4A2B3A;">
<div style="max-width:520px;margin:0 auto;background:#FFFFFF;border:3px solid #4A2B3A;border-radius:28px;padding:32px 28px;">
<div style="font-size:30px;font-weight:900;letter-spacing:1px;">Aimely <span style="color:#FF6B9D;">💌</span></div>
<h1 style="font-size:22px;margin:18px 0 10px;">绑定邮箱验证码</h1>
<p style="line-height:1.8;margin:0 0 14px;">你正在把这个邮箱绑定到 Aimely 的 QQ 登录账号，验证码是：</p>
<div style="background:#FFE3EC;border-radius:20px;padding:18px 20px;margin:18px 0;text-align:center;">
<span style="font-size:34px;font-weight:900;letter-spacing:8px;">${code}</span>
</div>
<p style="line-height:1.8;margin:0;">10 分钟内有效。绑定后，欢迎邮件、会员到账和内测发放都能发到这个邮箱，QQ 一键登录照常能用。不是你本人操作就忽略这封邮件。</p>
<p style="line-height:1.8;margin:18px 0 0;">—— Aimely 小方块团队</p>
</div>
</body>
</html>`,
      });
    } catch (e) {
      console.error("bind-email send failed", e);
      // 发信失败清掉状态, 不占 60 秒重发间隔, 用户可立刻重试
      await saveState(null).catch(() => {});
      return json({ ok: false, message: "验证码没发出去，检查邮箱再试" }, 502);
    }
    return json({ ok: true, message: "验证码已发到邮箱，填 6 位数字" });
  }

  // mode=verify
  const code = (body.code ?? "").trim();
  if (!state) {
    return json({ ok: false, message: "先发送验证码" }, 400);
  }
  if (Date.now() > state.exp) {
    await saveState(null).catch(() => {});
    return json({ ok: false, message: "验证码已过期，重新发一个" }, 400);
  }
  if (state.attempts >= MAX_ATTEMPTS) {
    await saveState(null).catch(() => {});
    return json({ ok: false, message: "试太多次了，重新发一个验证码" }, 429);
  }
  const hash = await sha256Hex(`${user.id}:${state.email}:${code}`);
  if (!/^\d{6}$/.test(code) || hash !== state.hash) {
    await saveState({ ...state, attempts: state.attempts + 1 })
      .catch(() => {});
    return json({ ok: false, message: "验证码不对，再对一遍" }, 400);
  }
  // 校验通过: 直接改账号邮箱。user_id 不变, QQ 绑定/情侣码/会员全保留。
  // 顺带把欢迎邮件标记清掉: QQ 首登时欢迎邮件发去了合成邮箱 (或没发成),
  // 绑上真邮箱后客户端会再触发 welcome-email, 这次能真收到。
  const userMeta = { ...(user.user_metadata ?? {}) } as Record<
    string,
    unknown
  >;
  delete userMeta.welcomeEmailClaim;
  const { error: updateError } = await admin.auth.admin.updateUserById(
    user.id,
    {
      email: state.email,
      email_confirm: true,
      app_metadata: {
        ...appMeta,
        bindEmail: null,
        emailBoundAt: new Date().toISOString(),
      },
      user_metadata: { ...userMeta, welcomeEmailSent: false },
    },
  );
  if (updateError) {
    console.error("bind-email update email failed", updateError.message);
    const taken = /already|registered|exists|duplicate/i.test(
      updateError.message ?? "",
    );
    return json({
      ok: false,
      message: taken
        ? "这个邮箱已经注册过 Aimely 了。请先退出，用这个邮箱登录，再在账号页绑定 QQ，会员和打卡不丢"
        : "绑定失败，稍后再试",
      emailTaken: taken,
    }, taken ? 409 : 500);
  }
  return json({
    ok: true,
    email: state.email,
    message: "邮箱绑定成功，欢迎邮件和会员通知以后发到这里",
  });
});
