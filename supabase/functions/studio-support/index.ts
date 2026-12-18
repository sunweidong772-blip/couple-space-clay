// 小方块工作室官网实时客服
// 访客: POST /session 建会话 -> POST /message 发消息 -> GET /messages 轮询回复
// 飞书: 访客消息经应用机器人推到 FEISHU_CHAT_ID 群; 东东在飞书回复
// (引用回复机器人消息, 或以 #S-XXXXXX 开头) -> 事件订阅回调
// POST /feishu/event -> 写入消息表 -> 访客轮询收到。
// 凭证只读服务端 Secret: FEISHU_APP_ID/FEISHU_APP_SECRET/
// FEISHU_VERIFICATION_TOKEN/FEISHU_ENCRYPT_KEY/FEISHU_CHAT_ID。
// 没配齐时 feishuConfigured=false, 留言照常入库, 不假装已接通。

const cors = {
"Access-Control-Allow-Origin": "*",
"Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
"Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
new Response(JSON.stringify(b), { status: s, headers: {...cors, "Content-Type": "application/json"}});

let _db:any=null;
async function getDb(){ if(!_db){ const {createClient}=await import("jsr:@supabase/supabase-js@2"); _db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);} return _db; }
const FEISHU = {
appId: Deno.env.get("FEISHU_APP_ID") || "",
appSecret: Deno.env.get("FEISHU_APP_SECRET") || "",
token: Deno.env.get("FEISHU_VERIFICATION_TOKEN") || "",
encryptKey: Deno.env.get("FEISHU_ENCRYPT_KEY") || "",
chatId: Deno.env.get("FEISHU_CHAT_ID") || "",
};
const feishuConfigured =!!(FEISHU.appId && FEISHU.appSecret && FEISHU.chatId);

async function sha256(s: string): Promise<string> {
const h = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const clean = (v: unknown, max: number) => String(v?? "").trim().slice(0, max);

async function getSession(code: string, secret: string) {
if (!/^S-[A-Z0-9]{6}$/.test(code) ||!secret) return null;
const { data} = await (await getDb()).from("support_sessions").select("*").eq("code", code).maybeSingle();
if (!data || data.visitor_secret_hash!== await sha256(secret)) return null;
return data;
}

// ---------- 飞书 ----------
let tenantToken = "", tenantTokenExp = 0;
async function feishuToken(): Promise<string> {
if (tenantToken && Date.now() < tenantTokenExp) return tenantToken;
const r = await fetch("https://open.feishu.cn/open-apis/auth/v3/tenant_access_token/internal", {
method: "POST", headers: { "Content-Type": "application/json"},
body: JSON.stringify({ app_id: FEISHU.appId, app_secret: FEISHU.appSecret}),
});
const d = await r.json();
if (!d.tenant_access_token) throw new Error("feishu token failed");
tenantToken = d.tenant_access_token;
tenantTokenExp = Date.now() + (d.expire - 120) * 1000;
return tenantToken;
}
async function feishuSend(text: string): Promise<string | null> {
const t = await feishuToken();
const r = await fetch("https://open.feishu.cn/open-apis/im/v1/messages?receive_id_type=chat_id", {
method: "POST",
headers: { "Content-Type": "application/json", Authorization: `Bearer ${t}`},
body: JSON.stringify({
receive_id: FEISHU.chatId, msg_type: "text",
content: JSON.stringify({ text}),
}),
});
const d = await r.json();
return d?.data?.message_id?? null;
}
async function pushToFeishu(sess: any, content: string, msgId: number) {
if (!feishuConfigured) return;
try {
const agent = await sessionAgent(sess);
const text = `${atAgent(agent)} 【Aimely客服${sess.agent_no ? "·工号"+sess.agent_no : ""}】${sess.nickname}` +
(sess.contact? `（联系方式：${sess.contact}）`: "") +
`\n${content}\n—— 回复方法：引用回复这条消息，或发「#${sess.code} 你的回复」；结束对话请引用回复「结束对话」` ;
const fid = await feishuSend(text);
if (fid) await (await getDb()).from("support_messages").update({ feishu_message_id: fid}).eq("id", msgId);
} catch (_) { /* 推送失败不影响入库 */}
}
// ---------- 多客服: 工号绑定飞书成员, 按在接量分配 ----------
async function listAgents() {
const { data } = await (await getDb()).from("support_agents").select("*")
.eq("status", "active").order("agent_no");
return data ?? [];
}
async function agentByOpenId(openId: string) {
if (!openId) return null;
const { data } = await (await getDb()).from("support_agents").select("*")
.eq("feishu_open_id", openId).maybeSingle();
return data;
}
// 分配: 已绑定+接单中+未满上限里在接最少者; 无人绑定时退回首位启用客服(兼容迁移期)
async function pickAgent() {
const agents = await listAgents();
const bound = agents.filter((a: any) => a.feishu_open_id && a.accepting);
if (!bound.length) return agents[0] ?? null;
const db = await getDb();
let best: any = null, bestLoad = Infinity;
for (const a of bound) {
const { count } = await db.from("support_sessions")
.select("id", { count: "exact", head: true})
.eq("assigned_agent_id", a.id).eq("human_status", "human");
const load = count ?? 0;
if (load < (a.max_concurrent ?? 5) && load < bestLoad) { best = a; bestLoad = load; }
}
return best; // 全满返回 null -> 排队, 谁先回复谁接
}
function atAgent(agent: any) {
return agent?.feishu_open_id
? `<at user_id="${agent.feishu_open_id}">${agent.display_name || "客服"}</at>`
: `<at user_id="all">所有人</at>`;
}
async function sessionAgent(sess: any) {
if (!sess?.assigned_agent_id) return null;
const { data } = await (await getDb()).from("support_agents").select("*")
.eq("id", sess.assigned_agent_id).maybeSingle();
return data;
}
// 飞书事件加密解密 (AES-256-CBC, key=sha256(encrypt_key), iv=密文前16字节)
async function feishuDecrypt(encrypt: string): Promise<any> {
const keyBytes = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(FEISHU.encryptKey)));
const raw = Uint8Array.from(atob(encrypt), (c) => c.charCodeAt(0));
const key = await crypto.subtle.importKey("raw", keyBytes, "AES-CBC", false, ["decrypt"]);
const plain = await crypto.subtle.decrypt({ name: "AES-CBC", iv: raw.slice(0, 16)}, key, raw.slice(16));
return JSON.parse(new TextDecoder().decode(plain));
}

async function closeHuman(sess: any, by: string) {
if (sess.human_status === "closed") return sess;
const db = await getDb();
await db.from("support_sessions").update({
human_status: "closed", closed_by: by, closed_at: new Date().toISOString(),
}).eq("id", sess.id);
await db.from("support_messages").insert({
session_id: sess.id, sender: "system",
content: by === "agent"
? "人工客服已结束本次对话，感谢您的耐心等待。方便的话，请为本次服务打个分哦。"
: "您已结束本次人工对话，感谢您的使用。方便的话，请为本次服务打个分哦。",
});
return { ...sess, human_status: "closed", closed_by: by };
}
async function handleFeishuEvent(req: Request): Promise<Response> {
let body = await req.json().catch(() => ({}));
if (body.encrypt) {
if (!FEISHU.encryptKey) return json({ error: "encrypt key not configured"}, 400);
body = await feishuDecrypt(body.encrypt).catch(() => ({}));
}
// URL 验证
if (body.type === "url_verification" || body.challenge) {
if (FEISHU.token && body.token && body.token!== FEISHU.token) return json({ error: "bad token"}, 401);
return json({ challenge: body.challenge});
}
if (FEISHU.token && body.header?.token && body.header.token!== FEISHU.token) {
return json({ error: "bad token"}, 401);
}
const ev = body.event;
if (ev?.message?.chat_id) { try { await (await getDb()).from("feishu_discovered_chat").upsert({id:1, chat_id: ev.message.chat_id, updated_at: new Date().toISOString()}); } catch(_){} }
if (body.header?.event_type!== "im.message.receive_v1" ||!ev?.message) return json({ ok: true});
if (!FEISHU.token) return json({ error: "feishu token not configured" }, 401); // 没配Token前防伪造客服回复
if (ev.sender?.sender_type === "app") return json({ ok: true}); // 机器人自己发的, 忽略
let text = "";
try { text = JSON.parse(ev.message.content || "{}").text || "";} catch (_) { /* ignore */}
text = text.replace(/@_user_\d+/g, "").trim();
if (!text) return json({ ok: true});
// 发送者身份: 客服按飞书 open_id 认人(工号绑定), 未绑定者记候选供后台绑定
const senderOpenId = ev.sender?.sender_id?.open_id || "";
const senderUnionId = ev.sender?.sender_id?.union_id || "";
let senderAgent = await agentByOpenId(senderOpenId);
if (senderOpenId && !senderAgent) {
try { await (await getDb()).from("support_agent_candidates").upsert({
feishu_open_id: senderOpenId, feishu_union_id: senderUnionId || null,
last_seen_at: new Date().toISOString(), last_text: text.slice(0, 200)}); } catch (_) {}
}
const bindM = text.match(/^绑定客服\s*([A-Za-z0-9]{6,12})$/);
if (bindM) {
const hash = await sha256(bindM[1].toUpperCase());
const db = await getDb();
const { data: target } = await db.from("support_agents").select("*")
.eq("bind_code_hash", hash).eq("status", "active").maybeSingle();
if (!target || !senderOpenId) {
if (feishuConfigured) await feishuSend("绑定失败：绑定码不对或已用过，请在后台重新生成绑定码后再发「绑定客服 绑定码」。").catch(() => {});
return json({ ok: true, matched: false, bind: false});
}
if (senderAgent && senderAgent.id !== target.id) {
if (feishuConfigured) await feishuSend(`你已绑定工号 ${senderAgent.agent_no}，一个飞书账号只能绑一个工号。换绑请先在后台解绑。`).catch(() => {});
return json({ ok: true, matched: false, bind: false});
}
const { error: bindErr } = await db.from("support_agents").update({
feishu_open_id: senderOpenId, feishu_union_id: senderUnionId || null,
bind_code_hash: null, bound_at: new Date().toISOString(),
last_seen_at: new Date().toISOString(), updated_at: new Date().toISOString(),
}).eq("id", target.id);
if (bindErr) {
if (feishuConfigured) await feishuSend("绑定失败：这个飞书账号可能已绑其他工号，请在后台检查。").catch(() => {});
return json({ ok: true, matched: false, bind: false});
}
if (feishuConfigured) await feishuSend(`绑定成功：${target.display_name}，工号 ${target.agent_no}。以后转人工会按在接量分配并 @ 你，引用回复用户消息即可接待。`).catch(() => {});
return json({ ok: true, matched: true, bind: true, agentNo: target.agent_no});
}
if (senderAgent) {
try { await (await getDb()).from("support_agents")
.update({ last_seen_at: new Date().toISOString()}).eq("id", senderAgent.id); } catch (_) {}
}

// 定位会话: 1) #S-XXXXXX 前缀 2) 引用回复机器人消息 (parent_id)
let sess: any = null, reply = text;
const m = text.match(/^#(S-[A-Z0-9]{6})\s*([\s\S]*)$/);
if (m) {
reply = m[2].trim();
sess = (await (await getDb()).from("support_sessions").select("*").eq("code", m[1]).maybeSingle()).data;
} else if (ev.message.parent_id) {
const { data: orig} = await (await getDb()).from("support_messages")
.select("session_id").eq("feishu_message_id", ev.message.parent_id).maybeSingle();
if (orig) sess = (await (await getDb()).from("support_sessions").select("*").eq("id", orig.session_id).maybeSingle()).data;
}
// 已有客服完成绑定后, 未绑定/已停用成员不能冒充客服回复或结束会话
if (sess && (!senderAgent || senderAgent.status !== "active")) {
const agents = await listAgents();
if (agents.some((a: any) => a.feishu_open_id)) {
if (feishuConfigured) await feishuSend("你还没绑定客服工号，回复不会送达用户。请让管理员在后台为你建工号并生成绑定码，在群里发「绑定客服 绑定码」完成绑定。").catch(() => {});
return json({ ok: true, matched: false, unbound: true});
}
}
if (sess && /^(结束对话|结束人工|结束接待)$/.test(reply)) {
await closeHuman(sess, "agent");
if (feishuConfigured) await feishuSend(`<at user_id="all">所有人</at> 会话 ${sess.code} 已由客服结束，用户端正在邀请评分。`).catch(() => {});
return json({ ok: true, matched: true, closed: true});
}
if (sess && sess.human_status === "closed") {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已结束，回复不会送达用户。`).catch(() => {});
return json({ ok: true, matched: true, closed: true});
}
if (!sess ||!reply) {
if (feishuConfigured) {
await feishuSend("没找到对应会话。回复访客请引用回复机器人那条消息，或以「#S-编号 回复内容」开头。").catch(() => {});
}
return json({ ok: true, matched: false});
}
if (ev.message.message_id) {
const { data: dup } = await (await getDb()).from("support_messages")
.select("id").eq("feishu_message_id", ev.message.message_id).eq("sender", "agent").maybeSingle();
if (dup) return json({ ok: true, matched: true, deduped: true});
}
// 排队会话谁先回复谁接: 认领并固定工号
if (senderAgent && !sess.assigned_agent_id) {
await (await getDb()).from("support_sessions").update({
assigned_agent_id: senderAgent.id, agent_no: senderAgent.agent_no,
assigned_at: new Date().toISOString(),
}).eq("id", sess.id);
sess = { ...sess, assigned_agent_id: senderAgent.id, agent_no: senderAgent.agent_no };
await (await getDb()).from("support_messages").insert({
session_id: sess.id, sender: "system",
content: `已为您转接人工客服 · 工号 ${senderAgent.agent_no}`,
});
}
const { error: insErr } = await (await getDb()).from("support_messages").insert({
session_id: sess.id, sender: "agent", content: reply.slice(0, 1000),
feishu_message_id: ev.message.message_id || null,
agent_id: senderAgent?.id || sess.assigned_agent_id || null,
});
if (insErr) return json({ ok: true, matched: true, deduped: true}); // 唯一索引拦并发重试
await (await getDb()).from("support_sessions").update({ last_agent_at: new Date().toISOString()}).eq("id", sess.id);
return json({ ok: true, matched: true});
}

// ---------- 主入口 ----------
Deno.serve(async (req) => {
if (req.method === "OPTIONS") return new Response("ok", { headers: cors});
const path = new URL(req.url).pathname.replace(/^.*studio-support/, "") || "/";

if (path === "/health") return json({ ok: true, feishuConfigured});
if (path === "/feishu/event" && req.method === "POST") return handleFeishuEvent(req);

if (path === "/session" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const nickname = clean(b.nickname, 30) || "访客";
const contact = clean(b.contact, 60);
const secret = crypto.randomUUID() + crypto.randomUUID();
for (let i = 0; i < 5; i++) {
const code = "S-" + [...crypto.getRandomValues(new Uint8Array(6))]
.map((n) => "ABCDEFGHJKMNPQRSTUVWXYZ23456789"[n % 31]).join("");
const { error} = await (await getDb()).from("support_sessions").insert({
code, visitor_secret_hash: await sha256(secret), nickname, contact,
});
if (!error) return json({ ok: true, sessionCode: code, visitorSecret: secret, feishuConfigured});
}
return json({ error: "create failed"}, 500);
}

if (path === "/message" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效，请刷新重试"}, 401);
const content = clean(b.content, 1000);
if (!content) return json({ error: "消息不能为空"}, 400);
if (sess.human_status === "closed") return json({ error: "本次人工对话已结束", closed: true}, 409);
// 防刷: 同会话每分钟最多 10 条
const since = new Date(Date.now() - 60_000).toISOString();
const { count} = await (await getDb()).from("support_messages")
.select("id", { count: "exact", head: true})
.eq("session_id", sess.id).eq("sender", "visitor").gte("created_at", since);
if ((count?? 0) >= 10) return json({ error: "发送太频繁，请稍等一分钟"}, 429);
const { data: msg, error} = await (await getDb()).from("support_messages")
.insert({ session_id: sess.id, sender: "visitor", content})
.select("id,created_at").single();
if (error) return json({ error: "发送失败"}, 500);
await (await getDb()).from("support_sessions").update({ last_visitor_at: new Date().toISOString()}).eq("id", sess.id);
await pushToFeishu(sess, content, msg.id);
return json({ ok: true, id: msg.id, feishuConfigured});
}

if (path === "/messages" && req.method === "GET") {
const u = new URL(req.url);
const sess = await getSession(clean(u.searchParams.get("sessionCode"), 20), clean(u.searchParams.get("visitorSecret"), 100));
if (!sess) return json({ error: "会话无效"}, 401);
const after = Math.max(0, parseInt(u.searchParams.get("after") || "0") || 0);
const { data} = await (await getDb()).from("support_messages")
.select("id,sender,content,created_at")
.eq("session_id", sess.id).gt("id", after).order("id").limit(100);
const curAgent = await sessionAgent(sess);
return json({ ok: true, messages: data?? [], feishuConfigured,
humanStatus: sess.human_status || "bot", agentNo: sess.agent_no || null,
agentName: curAgent?.display_name || null,
rating: sess.rating ?? null});
}

if (path === "/human/start" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效，请刷新重试"}, 401);
if (sess.human_status === "human" && sess.agent_no) {
const cur = await sessionAgent(sess);
return json({ ok: true, agentNo: sess.agent_no, agentName: cur?.display_name || null, humanStatus: "human", feishuConfigured});
}
const agent = await pickAgent();
const db = await getDb();
await db.from("support_sessions").update({
human_status: "human", agent_no: agent?.agent_no || null,
assigned_agent_id: agent?.id || null,
assigned_at: agent ? new Date().toISOString() : null,
closed_by: null, closed_at: null,
rating: null, rating_comment: "", rated_at: null,
}).eq("id", sess.id);
if (agent) {
await db.from("support_agents").update({ last_assigned_at: new Date().toISOString()}).eq("id", agent.id);
await db.from("support_messages").insert([
{ session_id: sess.id, sender: "system",
  content: `已为您转接人工客服 · 工号 ${agent.agent_no}` },
{ session_id: sess.id, sender: "agent", agent_id: agent.id,
  content: `您好，我是 Aimely 官方客服，工号 ${agent.agent_no}。很高兴为您服务，请把您遇到的问题告诉我，我会认真帮您处理。` },
]);
} else {
await db.from("support_messages").insert({
session_id: sess.id, sender: "system",
content: "已为您转接人工客服，客服接入后会显示工号，请稍等片刻，把问题先发给我也可以。",
});
}
if (feishuConfigured) {
await feishuSend(`${atAgent(agent)} 【Aimely客服】有用户转人工啦（会话 ${sess.code}${agent ? "，已分配工号 "+agent.agent_no : "，待认领"}），请引用回复用户消息接待，结束时引用回复「结束对话」。`).catch(() => {});
}
return json({ ok: true, agentNo: agent?.agent_no || null, agentName: agent?.display_name || null, humanStatus: "human", feishuConfigured});
}

if (path === "/human/end" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效"}, 401);
await closeHuman(sess, "visitor");
if (feishuConfigured) {
await feishuSend(`<at user_id="all">所有人</at> 会话 ${sess.code} 已由用户结束人工对话，用户端正在邀请评分。`).catch(() => {});
}
return json({ ok: true, humanStatus: "closed", agentNo: sess.agent_no || null});
}

if (path === "/rating" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效"}, 401);
const score = Math.round(Number(b.score) || 0);
if (score < 1 || score > 5) return json({ error: "评分需为 1-5 星"}, 400);
if (sess.human_status !== "closed") return json({ error: "对话结束后才能评分"}, 409);
if (sess.rating) return json({ ok: true, alreadyRated: true, rating: sess.rating});
const comment = clean(b.comment, 300);
await (await getDb()).from("support_sessions").update({
rating: score, rating_comment: comment, rated_at: new Date().toISOString(),
}).eq("id", sess.id);
if (feishuConfigured) {
const stars = "★".repeat(score) + "☆".repeat(5 - score);
await feishuSend(`<at user_id="all">所有人</at> 【Aimely客服评分】会话 ${sess.code}（工号 ${sess.agent_no || "-"}）用户评分 ${stars} ${score} 星` +
(comment ? `\n评价：${comment}` : "\n用户未填写文字评价。")).catch(() => {});
}
return json({ ok: true, rating: score});
}

return json({ error: "not found"}, 404);
});
