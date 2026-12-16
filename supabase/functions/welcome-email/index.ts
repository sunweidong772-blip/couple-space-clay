// Aimely 注册成功欢迎邮件
// App 首次登录成功后调用（带用户 JWT）。只发一次：
// 1) 先查 user_metadata.welcomeEmailSent，已发直接返回；
// 2) 用 QQ SMTP 发欢迎邮件；
// 3) 用 service role 把 welcomeEmailSent 写回 metadata。
// 收件邮箱只取 JWT 对应账号的邮箱，不信任请求体，避免被当群发中继滥用。
//
// 需要的环境变量（Supabase secrets，不要写进代码）：
// SMTP_USER 发件 QQ 邮箱
// SMTP_PASS QQ 邮箱 SMTP 授权码（不是 QQ 密码）
// 可选：SMTP_HOST（默认 smtp.qq.com）、SMTP_PORT（默认 465）、
// SMTP_FROM（默认同 SMTP_USER）、SMTP_FROM_NAME（默认 Aimely）
// SUPABASE_URL / SUPABASE_ANON_KEY / SUPABASE_SERVICE_ROLE_KEY 由平台自动注入。

import { createClient} from "jsr:@supabase/supabase-js@2";
import { SMTPClient} from "https://deno.land/x/denomailer@1.6.0/mod.ts";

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
来群里反馈问题、提想法，还有新版本抢先体验。
</div>
</div>

<p style="line-height:1.8;margin:18px 0 0;">愿你们的每一天，都有人惦记。<br>—— Aimely 小方块团队</p>
</div>
</body>
</html>`;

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

// 只发一次
if (user.user_metadata?.welcomeEmailSent === true) {
return json({ ok: true, alreadySent: true});
}

const smtpHost = Deno.env.get("SMTP_HOST")?? "smtp.qq.com";
const smtpPort = Number(Deno.env.get("SMTP_PORT")?? "465");
const from = Deno.env.get("SMTP_FROM")?? smtpUser;
const fromName = Deno.env.get("SMTP_FROM_NAME")?? "Aimely";

const client = new SMTPClient({
connection: {
hostname: smtpHost,
port: smtpPort,
tls: smtpPort === 465,
auth: { username: smtpUser, password: smtpPass},
},
});

try {
await client.send({
from: `${fromName} <${from}>`,
to: user.email,
subject,
content: textBody,
html: htmlBody,
});
} catch (e) {
console.error("welcome email send failed", e);
return json({ error: "send failed"}, 502);
} finally {
await client.close().catch(() => {});
}

// 写回标记（合并保留原 metadata）
const admin = createClient(supabaseUrl, serviceRoleKey);
const { error: markError} = await admin.auth.admin.updateUserById(
user.id,
{
user_metadata: {
...(user.user_metadata?? {}),
welcomeEmailSent: true,
welcomeEmailSentAt: new Date().toISOString(),
},
},
);
if (markError) {
// 邮件已发但标记失败：如实返回，App 侧会再写一次标记兜底
console.error("mark welcomeEmailSent failed", markError);
return json({ ok: true, sent: true, marked: false});
}

return json({ ok: true, sent: true, marked: true});
});
