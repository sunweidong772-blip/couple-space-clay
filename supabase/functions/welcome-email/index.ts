// Aimely 注册成功欢迎邮件
// App 首次登录成功后调用（带用户 JWT）。只发一次，三重防重：
// 1) App 本地按邮箱标记 + 只在 signedIn 事件触发（会话恢复不触发）；
// 2) 本函数先查 user_metadata.welcomeEmailSent，已发直接返回；
// 3) 发送前先写占位标记（带随机 claim token），等一小会儿再回读确认
// 占位还是自己的才发送——并发调用只有一个能拿到占位。
// 收件邮箱只取 JWT 对应账号的邮箱，不信任请求体，避免被当群发中继滥用。
//
// 主题乱码修复：不再用 denomailer（它把含空格的中文主题编成非法
// encoded-word，QQ 邮箱显示 =?utf-8?Q?... 原始串）。这里自写最小
// SMTP 客户端，主题按 RFC 2047 用 UTF-8 Base64 encoded-word 分段编码，
// 正文 text/html 均 base64，QQ 邮箱可正确显示中文主题。
//
// 需要的环境变量（Supabase secrets，不要写进代码）：
// SMTP_USER 发件 QQ 邮箱
// SMTP_PASS QQ 邮箱 SMTP 授权码（不是 QQ 密码）
// 可选：SMTP_HOST（默认 smtp.qq.com）、SMTP_PORT（默认 465）、
// SMTP_FROM（默认同 SMTP_USER）、SMTP_FROM_NAME（默认 Aimely）
// SUPABASE_URL / SUPABASE_ANON_KEY / SUPABASE_SERVICE_ROLE_KEY 由平台自动注入。

import { createClient} from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
"Access-Control-Allow-Origin": "*",
"Access-Control-Allow-Headers":
"authorization, x-client-info, apikey, content-type",
"Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
return new Response(JSON.stringify(body), {
status,
headers: {...corsHeaders, "Content-Type": "application/json"},
});
}

const subject = "欢迎来到 Aimely 💌 注册成功啦～";

const textBody = `欢迎注册 Aimely～

你和 Ta 的小空间已经准备好了：绑定情侣码，就能一起报备日常、点菜、记纪念日、打卡攒积分啦。


月卡 ¥12 / 季卡 ¥30 / 年卡 ¥98
免广告、补签免费、打卡积分双倍，更多小惊喜慢慢解锁。
在 App「我的 → 会员中心」就能开通。


1109731425
来群里反馈问题、提想法，还有新版本抢先体验。

愿你们的每一天，都有人惦记。
—— Aimely 小方块团队`;

const htmlBody = `<!doctype html>
<html lang="zh-CN">
<body style="margin:0;padding:24px;background:#FFF6F8;font-family:-apple-system,'PingFang SC','Microsoft YaHei',sans-serif;color:#4A2B3A;">
<div style="max-width:520px;margin:0 auto;background:#FFFFFF;border:3px solid #4A2B3A;border-radius:28px;padding:32px 28px;">
<div style="font-size:30px;font-weight:900;letter-spacing:1px;">Aimely <span style="color:#FF6B9D;">💌</span></div>
<h1 style="font-size:22px;margin:18px 0 10px;">欢迎注册 Aimely～</h1>
<p style="line-height:1.8;margin:0 0 14px;">你和 Ta 的小空间已经准备好了：绑定情侣码，就能一起报备日常、点菜、记纪念日、打卡攒积分啦。</p>
<div style="background:#FFE3EC;border-radius:20px;padding:18px 20px;margin:18px 0;">
<div style="font-weight:900;font-size:17px;margin-bottom:8px;">✨ Aimely 会员</div>
<div style="line-height:1.9;">
月卡 <b>¥12</b>　·　季卡 <b>¥30</b>　·　年卡 <b>¥98</b><br>
免广告、补签免费、打卡积分双倍，更多小惊喜慢慢解锁。<br>
在 App「我的 → 会员中心」就能开通。
</div>
</div>
<div style="background:#FFF0C9;border-radius:20px;padding:18px 20px;margin:18px 0;">
<div style="font-weight:900;font-size:17px;margin-bottom:8px;">🐧 官方 QQ 群</div>
<div style="line-height:1.9;">
群号 <b style="font-size:20px;letter-spacing:2px;">1109731425</b><br>
<a href="mqqapi://card/show_pslcard?src_type=internal&amp;version=1&amp;uin=1109731425&amp;card_type=group&amp;source=qrcode" style="display:inline-block;margin:10px 0;padding:12px 28px;background:#F06A93;color:#FFFFFF;border-radius:999px;text-decoration:none;font-weight:900;">一键加群</a><br>
来群里反馈问题、提想法，还有新版本抢先体验。
</div>
</div>
<p style="line-height:1.8;margin:18px 0 0;">愿你们的每一天，都有人惦记。<br>—— Aimely 小方块团队</p>
</div>
</body>
</html>`;

// ---------- RFC 2047 encoded-word（UTF-8 Base64，分段不切断多字节字） ----------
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

// ---------- 最小 SMTP 客户端（465 TLS / AUTH LOGIN） ----------
async function sendMail(opts: {
host: string;
port: number;
user: string;
pass: string;
from: string;
fromName: string;
to: string;
}): Promise<void> {
const boundary = `aimely-${crypto.randomUUID()}`;
const message = [
`From: ${encodeHeaderText(opts.fromName)} <${opts.from}>`,
`To: <${opts.to}>`,
`Subject: ${encodeHeaderText(subject)}`,
`Date: ${new Date().toUTCString()}`,
`Message-ID: <${crypto.randomUUID()}@aimely>`,
"MIME-Version: 1.0",
`Content-Type: multipart/alternative; boundary="${boundary}"`,
"",
`--${boundary}`,
'Content-Type: text/plain; charset="utf-8"',
"Content-Transfer-Encoding: base64",
"",
base64Wrap(textBody),
`--${boundary}`,
'Content-Type: text/html; charset="utf-8"',
"Content-Transfer-Encoding: base64",
"",
base64Wrap(htmlBody),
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
// 最后一行可能不完整，留待下次
for (let i = 0; i < lines.length - 1; i++) {
const m = lines[i].match(/^(\d{3})([ -])/);
if (m && m[2] === " ") {
buf = lines.slice(i + 1).join("\r\n");
return Number(m[1]);
}
}
const { value, done} = await reader.read();
if (done) throw new Error("smtp connection closed");
buf += dec.decode(value, { stream: true});
}
}
async function cmd(line: string, expect: number): Promise<void> {
await writer.write(enc.encode(line + "\r\n"));
const code = await readReply();
if (code!== expect) throw new Error(`smtp ${line.split(" ")[0]} -> ${code}`);
}

try {
if ((await readReply())!== 220) throw new Error("smtp greeting");
await cmd("EHLO aimely", 250);
await cmd("AUTH LOGIN", 334);
await cmd(btoa(opts.user), 334);
await cmd(btoa(opts.pass), 235);
await cmd(`MAIL FROM:<${opts.from}>`, 250);
await cmd(`RCPT TO:<${opts.to}>`, 250);
await cmd("DATA", 354);
// dot-stuffing：行首的. 再加一个.
const stuffed = message.replace(/^\./gm, "..");
await writer.write(enc.encode(stuffed + "\r\n.\r\n"));
if ((await readReply())!== 250) throw new Error("smtp data rejected");
await cmd("QUIT", 221).catch(() => {});
} finally {
try {
writer.releaseLock();
} catch (_) { /* ignore */}
try {
reader.releaseLock();
} catch (_) { /* ignore */}
try {
conn.close();
} catch (_) { /* ignore */}
}
}

Deno.serve(async (req: Request) => {
if (req.method === "OPTIONS") {
return new Response("ok", { headers: corsHeaders});
}
if (req.method!== "POST") return json({ error: "method not allowed"}, 405);

const supabaseUrl = Deno.env.get("SUPABASE_URL")?? "";
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")?? "";
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?? "";
const smtpUser = Deno.env.get("SMTP_USER")?? "";
const smtpPass = Deno.env.get("SMTP_PASS")??
Deno.env.get("SMTP_PASSWORD")?? "";
if (!supabaseUrl ||!anonKey ||!serviceRoleKey) {
return json({ error: "supabase env missing"}, 500);
}
if (!smtpUser ||!smtpPass) {
return json({ error: "smtp env missing: set SMTP_USER / SMTP_PASS"}, 500);
}

// 校验调用者身份：必须带已登录用户的 JWT
const authHeader = req.headers.get("Authorization")?? "";
if (!authHeader.startsWith("Bearer ")) {
return json({ error: "missing authorization"}, 401);
}
const userClient = createClient(supabaseUrl, anonKey, {
global: { headers: { Authorization: authHeader}},
});
const { data: userData, error: userError} = await userClient.auth
.getUser();
const user = userData?.user;
if (userError ||!user?.email) {
return json({ error: "invalid session"}, 401);
}

// QQ 首登合成邮箱收不到信：直接跳过且不写已发标记，
// 等用户在账号页绑定真邮箱 (bind-email) 后客户端会再触发本函数。
if ((user.email ?? "").toLowerCase().endsWith("@qq.aimely.local")) {
return json({ ok: true, skipped: "synthetic email" });
}

// 只发一次：已发标记直接返回
if (user.user_metadata?.welcomeEmailSent === true) {
return json({ ok: true, alreadySent: true});
}

const admin = createClient(supabaseUrl, serviceRoleKey);
const claim = crypto.randomUUID();

// 先占位再发送：写标记 + claim token
const { error: claimError} = await admin.auth.admin.updateUserById(
user.id,
{
user_metadata: {
...(user.user_metadata?? {}),
welcomeEmailSent: true,
welcomeEmailClaim: claim,
welcomeEmailSentAt: new Date().toISOString(),
},
},
);
if (claimError) {
console.error("claim welcomeEmailSent failed", claimError);
return json({ error: "claim failed"}, 500);
}

// 等并发调用的占位落定后回读：占位不是自己的说明别人已在发，放弃
await new Promise((r) => setTimeout(r, 800));
const { data: fresh} = await admin.auth.admin.getUserById(user.id);
if (fresh?.user?.user_metadata?.welcomeEmailClaim!== claim) {
return json({ ok: true, alreadySent: true});
}

const smtpHost = Deno.env.get("SMTP_HOST")?? "smtp.qq.com";
const smtpPort = Number(Deno.env.get("SMTP_PORT")?? "465");
const from = Deno.env.get("SMTP_FROM")?? smtpUser;
const fromName = Deno.env.get("SMTP_FROM_NAME")?? "Aimely";

try {
await sendMail({
host: smtpHost,
port: smtpPort,
user: smtpUser,
pass: smtpPass,
from,
fromName,
to: user.email,
});
} catch (e) {
console.error("welcome email send failed", e);
// 发送失败回滚占位（仅当占位仍是自己的），下次登录可重试
const { data: cur} = await admin.auth.admin.getUserById(user.id);
if (cur?.user?.user_metadata?.welcomeEmailClaim === claim) {
await admin.auth.admin.updateUserById(user.id, {
user_metadata: {
...(cur.user.user_metadata?? {}),
welcomeEmailSent: false,
welcomeEmailClaim: null,
},
}).catch(() => {});
}
return json({ error: "send failed"}, 502);
}

return json({ ok: true, sent: true, marked: true});
});
