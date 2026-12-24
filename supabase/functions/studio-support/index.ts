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
async function rememberFeishuRef(fid: string | null, sessionId: string | null, ticketId: string | null = null) {
if (!fid) return;
try { await (await getDb()).from("support_feishu_refs").upsert({
feishu_message_id: fid, session_id: sessionId, ticket_id: ticketId}); } catch (_) {}
}
async function feishuNotify(text: string, sessionId: string | null, ticketId: string | null = null) {
const fid = await feishuSend(text).catch(() => null);
await rememberFeishuRef(fid, sessionId, ticketId);
return fid;
}
async function pushToFeishu(sess: any, content: string, msgId: number) {
if (!feishuConfigured) return;
try {
const agent = await sessionAgent(sess);
const text = `${atAgent(agent)} 【Aimely客服${sess.agent_no ? "·工号"+sess.agent_no : ""}】${sess.nickname}` +
(sess.contact? `（联系方式：${sess.contact}）`: "") +
`\n${content}\n—— 回复方法：引用回复这条消息，或发「#${sess.code} 你的回复」；结束对话请引用回复「结束对话」` ;
const fid = await feishuSend(text);
await rememberFeishuRef(fid, sess.id);
if (fid) await (await getDb()).from("support_messages").update({ feishu_message_id: fid}).eq("id", msgId);
} catch (_) { /* 推送失败不影响入库 */}
}
// ---------- 多客服: 工号绑定飞书成员, 按在接量分配 ----------
async function listAgents() {
const { data } = await (await getDb()).from("support_agents").select("*")
.eq("status", "active").order("agent_no");
for(const a of data??[]){AGENT_GROUP[a.id]=a.group_key||"default";AGENT_RANK[a.id]=ROLE_RANK[roleOf(a)]||1;}
return data ?? [];
}
async function agentByOpenId(openId: string) {
if (!openId) return null;
const { data } = await (await getDb()).from("support_agents").select("*")
.eq("feishu_open_id", openId).maybeSingle();
return data;
}
// 权限分级: gm 总经理(1314, 全权, 可接入任意会话) > supervisor 主管(任意会话/工单)
// > agent 见习客服(仅自己接待或未分配的会话/工单)
// 等级可配置: 默认值仅作配置表未就绪时兜底, 生效名单以 support_role_config(active) 为准
let ROLE_LABEL: Record<string,string> = { agent:"见习客服", specialist:"客服专员", senior_specialist:"高级专员", supervisor:"主管", chief:"首席客服", director:"总监", founder:"创始人" };
let ROLE_RANK: Record<string,number> = { agent:1, specialist:2, senior_specialist:3, supervisor:4, chief:5, director:6, founder:7 };
let ROLE_PERMS: Record<string,any> = {};
let ROLE_QUOTA: Record<string,number|null> = { agent:0, specialist:0, senior_specialist:7, supervisor:30, chief:90, director:365, founder:null };
let ROLE_COLOR: Record<string,string> = { agent:"#f472b6", specialist:"#34d399", senior_specialist:"#38bdf8", supervisor:"#a78bfa", chief:"#fb7185", director:"#1e3a5f", founder:"#d97706" };
let AGENT_GROUP: Record<string,string> = {};
let AGENT_RANK: Record<string,number> = {};
let ROLE_AVATAR: Record<string,string> = {};
let ROLE_PLATE: Record<string,string> = {};
let ROLE_MANAGE: Record<string,boolean> = {};
let ROLE_CONFIG: any[] = [];
let roleConfigAt = 0;
async function ensureRoles(){
 if(Date.now()-roleConfigAt < 60000 && ROLE_CONFIG.length) return;
 try{
  const {data} = await (await getDb()).from("support_role_config").select("*").eq("active",true).order("rank");
  if(data?.length){
   ROLE_CONFIG=data; ROLE_LABEL={}; ROLE_RANK={}; ROLE_AVATAR={}; ROLE_PLATE={}; ROLE_MANAGE={}; ROLE_PERMS={}; ROLE_QUOTA={}; ROLE_COLOR={};
   for(const r of data){ ROLE_LABEL[r.role_key]=r.label; ROLE_RANK[r.role_key]=r.rank;
    ROLE_AVATAR[r.role_key]=r.avatar; ROLE_PLATE[r.role_key]=r.plate; ROLE_MANAGE[r.role_key]=!!r.can_manage;
    ROLE_PERMS[r.role_key]=r.permissions||{}; ROLE_QUOTA[r.role_key]=r.compensation_days; ROLE_COLOR[r.role_key]=r.plate_color||"#64748b"; }
  }
  roleConfigAt=Date.now();
 }catch(_){}
}
const roleOf = (a: any) => a?.role === "gm" ? "founder" : a?.role === "senior" ? "senior_specialist" : (a?.role || "agent");
const snapOf = (a: any) => a ? { agent_id: a.id, agent_no: a.agent_no, agent_role: roleOf(a) } : { agent_id: null, agent_no: null, agent_role: null };
const rankOf = (a:any) => ROLE_RANK[roleOf(a)] || 1;
// 个人头像优先(自己上传/管理后台更换), 没有才用等级默认 v4; 版本号失效缓存
const avatarOf = (a:any) => {
  if(a?.avatar_url) return a.avatar_url.startsWith("data:") ? a.avatar_url
    : a.avatar_url + (a.avatar_url.includes("?")?"&":"?") + "v=" + (a.avatar_version||0);
  const d = ROLE_AVATAR[roleOf(a)] || ('cs-avatars/cs_avatar_'+roleOf(a)+'_v4.png');
  return d.replace(/_v[23]\.png$/, '_v4.png');
};
const isManager = (a: any) => rankOf(a) >= 4; // 主管起
const sameGroup = (a:any, otherId:string|null) => !!otherId && (AGENT_GROUP[otherId]||"default") === (a?.group_key||"default");
// 七级权限(东东权限表): 查看含质检旁听(高级专员带教本组, 主管起全部)
const canAccessSession = (a: any, sess: any) => !!a && (
  !sess.assigned_agent_id || sess.assigned_agent_id === a.id || rankOf(a) >= 5 ||
  ((rankOf(a) === 3 || rankOf(a) === 4) && sameGroup(a, sess.assigned_agent_id)));
const canReplySession = (a:any,sess:any) => !!a && (sess.assigned_agent_id === a.id ||
  (!sess.assigned_agent_id && roleOf(a) !== "founder"));
// 强行接入: 必须比当前接待客服等级高(主管起且高于对方), 同级/低级不能抢
const canTakeoverSession = (a:any,sess:any) => !!a && sess.human_status !== "closed" &&
  sess.assigned_agent_id !== a.id &&
  (roleOf(a) === "founder" || !sess.assigned_agent_id ||
    (rankOf(a) >= 4 && rankOf(a) > (AGENT_RANK[sess.assigned_agent_id] || 1)));
const canTransferSession = (a:any,sess:any) => !!a && (sess.assigned_agent_id === a.id || rankOf(a) >= 4);
const canCloseSession = canTransferSession;
const canAccessTicket = (a: any, t: any) => !!a && (
  !t.assigned_agent_id || t.assigned_agent_id === a.id || rankOf(a) >= 5 ||
  ((rankOf(a) === 3 || rankOf(a) === 4) && sameGroup(a, t.assigned_agent_id)));
async function auditLog(actor:any, action:string, targetType="", targetId="", detail:any={}) {
  try { await (await getDb()).from("support_audit_logs").insert({
    actor_agent_id: actor?.id||null, actor_agent_no: actor?.agent_no||null,
    actor_role: actor?roleOf(actor):null, action, target_type:targetType,
    target_id:String(targetId||""), detail }); } catch(_){}
}
const REVIEW_INVITE = "本次会话即将结束，能给您把问题解决好真的非常开心，方便的话麻烦给本次服务点亮五个小星星，您的鼓励就是我的最大动力。期待下次再见啦，拜拜～";
const TAKEOVER_APOLOGY = "很抱歉我的同事未能解决您的问题，接下来由我继续为您服务，一定帮您处理好。请您稍等一分钟，我先看下您的问题；如方便，也请您再简单描述一下。";
const transferCopy = (agent: any) =>
`当前对话已由${ROLE_LABEL[roleOf(agent)]}接起，接下来由 ta 继续为您服务，请您放心。`;
const transferringCopy = (agent: any) =>
`正在为您转接${ROLE_LABEL[roleOf(agent)]}为您继续服务，请您稍等。`;
// 报错人话化
const friendlyErr = (m:string) => ({USER_NOT_FOUND:"没找到这个注册邮箱，请核对用户在 App 注册用的邮箱（管理员邮箱如果没注册 App 也查不到）",
CANNOT_BAN_ADMIN:"管理员账号不能封禁",PLAN_INVALID:"套餐不对",DAYS_RANGE:"天数超出范围"} as any)[m] || m;
async function triggerMemberEmail(){
 try{ const r=await fetch(Deno.env.get("SUPABASE_URL")+"/functions/v1/member-email",
  {method:"POST",headers:{Authorization:"Bearer "+Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),"Content-Type":"application/json"},body:"{}"});
  const d=await r.json().catch(()=>({})); return {sent:d.sent??0,failed:d.failed??0}; }catch(_){ return {sent:0,failed:1}; }
}
// 封禁通知/申诉结果邮件: 触发器已入队 ban_email_outbox, 这里触发发送
async function triggerBanEmail(){
 try{ const r=await fetch(Deno.env.get("SUPABASE_URL")+"/functions/v1/ban-email",
  {method:"POST",headers:{Authorization:"Bearer "+Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),"Content-Type":"application/json"},body:"{}"});
  const d=await r.json().catch(()=>({})); return {sent:d.sent??0,failed:d.failed??0}; }catch(_){ return {sent:0,failed:1}; }
}
function welcomeOf(agent: any) {
const r = roleOf(agent);
if (r === "founder") return `您好，我是 Aimely 创始人。您的问题我来亲自处理，请把情况详细告诉我，一定给您一个满意的答复。`;
if (r === "chief") return `您好，我是 Aimely 首席客服。很高兴为您服务，您的问题交给我，请放心告诉我。`;
if (r === "director") return `您好，我是 Aimely 客服总监。很高兴为您服务，请把您遇到的问题告诉我，我会认真帮您处理。`;
if (r === "supervisor") return `您好，我是 Aimely 客服主管。很高兴为您服务，请把您遇到的问题告诉我，我来帮您处理。`;
if (r === "senior_specialist") return `您好，我是 Aimely 高级专员。很高兴为您服务，请把您遇到的问题告诉我，我会认真帮您处理。`;
if (r === "specialist") return `您好，我是 Aimely 客服专员。很高兴为您服务，请把您遇到的问题告诉我，我会认真帮您处理。`;
return `您好，我是 Aimely ${ROLE_LABEL[roleOf(agent)]||"见习客服"}。很高兴为您服务，请把您遇到的问题告诉我，我会认真帮您处理。`;
}
// 分配规则(东东定版): 只有下线/不在线不能分配; 在线接单优先,
// 无在线或在线全满/排队积压时忙碌客服可被分配(负载最低优先);
// 创始人同样适用(在线/忙碌可分配, 下线不分配), 不再排除自动分配。
async function pickAgent() {
if(!inServiceHours()) return null;
const agents = await listAgents();
const eligible = agents.filter((a: any) => (a.feishu_open_id || a.password_hash) && a.presence !== "offline" && (a.presence === "online" || a.presence === "busy"));
if (!eligible.length) return null;
const db = await getDb();
const loads = new Map<string,number>();
for (const a of eligible) {
const { count } = await db.from("support_sessions")
.select("id", { count: "exact", head: true})
.eq("assigned_agent_id", a.id).eq("human_status", "human");
loads.set(a.id, count ?? 0);
}
const pickFrom = (pool:any[]) => {
let best:any=null, bestLoad=Infinity;
for (const a of pool) { const load=loads.get(a.id)??0;
if (load < (a.max_concurrent ?? 5) && load < bestLoad) { best=a; bestLoad=load; } }
return best;
};
return pickFrom(eligible.filter((a:any)=>a.presence==="online"))
  || pickFrom(eligible.filter((a:any)=>a.presence==="busy"));
}
function atAgent(agent: any) {
return agent?.feishu_open_id
? `<at user_id="${agent.feishu_open_id}">${ROLE_LABEL[roleOf(agent)]}工号${agent.agent_no}</at>`
: `<at user_id="all">所有人</at>`;
}
async function sessionAgent(sess: any) {
if (!sess?.assigned_agent_id) return null;
const { data } = await (await getDb()).from("support_agents").select("*")
.eq("id", sess.assigned_agent_id).maybeSingle();
return data;
}

// ---------- 接待时长/排队/离线留言/快捷回复/敏感词 ----------
function durationText(sess: any) {
if (!sess?.assigned_at) return "";
const sec = Math.max(0, Math.round((Date.now() - Date.parse(sess.assigned_at)) / 1000));
return sec >= 60 ? `${Math.floor(sec/60)}分${sec%60}秒` : `${sec}秒`;
}
const SENSITIVE = ["傻逼","操你妈","滚蛋","刷单","赌博","私下交易","微信转账给我","加我微信私聊","代充","外挂"];
function maskSensitive(text: string) {
let out = text, hit = false;
for (const w of SENSITIVE) if (out.includes(w)) { out = out.split(w).join("***"); hit = true; }
return { text: out, hit };
}
const QUICK_REPLIES: Record<string,string> = {
"1": "您好，我先帮您查询一下，请稍等一分钟，查到马上回复您。",
"2": "您的问题已记录，退款/补天数会按规则处理：没到账或重复支付补对应天数，退款按剩余天数比例退，处理后会在这里通知您。",
"3": "会员开通后两个人一起生效，请回到会员页下拉刷新看天数；还没到账请把支付截图和情侣码发给我，我马上核实补上。",
"4": "绑定方法：一人在绑定页生成配对码，另一人输入配对码即可，配对码24小时有效；乱填会报错，请核对后再试。",
"5": "非常感谢您的理解和耐心，还有其他需要我帮忙的吗？",
"6": "您的工单已收到，客服正在跟进处理，处理结果会在客服页「我的工单」里同步，也会通过您留的联系方式通知您，请放心。",
};
async function queueInfo(sess: any) {
if (!sess || sess.human_status !== "human" || sess.assigned_agent_id) return null;
const { data } = await (await getDb()).from("support_sessions").select("id,created_at")
.eq("human_status", "human").is("assigned_agent_id", null).order("created_at");
const idx = (data ?? []).findIndex((x: any) => x.id === sess.id);
return idx >= 0 ? idx + 1 : null;
}
const inServiceHours=()=>{const h=Number(new Intl.DateTimeFormat("en-US",{timeZone:"Asia/Shanghai",hour:"numeric",hour12:false}).format(new Date()));return h>=9&&h<18;};
const SERVICE_HOURS_MSG="您好，人工客服工作时间为每日 9:00–18:00，非工作时间由智能客服小me接待。您的留言与工单将在工作时间优先处理，感谢理解。";
async function enforceServiceHours(){if(inServiceHours())return true;try{const db=await getDb();await db.from("support_agents").update({presence:"offline",updated_at:new Date().toISOString()}).neq("presence","offline");
const {data:humans}=await db.from("support_sessions").select("id").eq("human_status","human").limit(200);
for(const h of humans??[]){await db.from("support_sessions").update({human_status:"closed",closed_by:"service_hours",closed_at:new Date().toISOString()}).eq("id",h.id).eq("human_status","human");
await db.from("support_messages").insert({session_id:h.id,sender:"system",content:SERVICE_HOURS_MSG+" 本次人工接待已结束，接下来由小me继续为您服务，您可以留言或提交工单。"});}
}catch(_){}return false;}
async function anyOnlineAgent() {
if(!(await enforceServiceHours())) return false;
const agents = await listAgents();
// 在线判定只看 presence+心跳新鲜度, 不看 accepting:
// accepting 只决定自动分配(创始人不参与自动分配 accepting=false),
// 在线但不自动接单的客服仍在线, 用户应排队等待接入, 绝不显示离线留言。
// 网页/App客服靠30秒心跳: last_seen 超10分钟视为已离开; 飞书客服手动上下线不查心跳。
return agents.some((a: any) => {
  if ((a.presence || "online") !== "online") return false;
  if (a.feishu_open_id) return true;
  if (!a.password_hash) return false;
  const seen = a.last_seen_at ? Date.parse(a.last_seen_at) : 0;
  return Date.now() - seen < 10 * 60_000;
});
}
async function assignNextQueued(agent: any) {
if (!inServiceHours()) return;
if (!agent || !(agent.feishu_open_id || agent.password_hash) || agent.presence === "offline" || !["online","busy"].includes(agent.presence)) return;
const db = await getDb();
const { count } = await db.from("support_sessions").select("id", { count: "exact", head: true })
.eq("assigned_agent_id", agent.id).eq("human_status", "human");
if ((count ?? 0) >= (agent.max_concurrent ?? 5)) return;
const { data: next } = await db.from("support_sessions").select("*")
.eq("human_status", "human").is("assigned_agent_id", null)
.order("created_at").limit(1).maybeSingle();
if (!next) return;
if (agent.presence === "busy") {
  // 忙碌兜底: 有在线接单客服未满时优先在线, 忙碌不抢; 排队积压(>1)时忙碌分担
  const { count: qCount } = await db.from("support_sessions").select("id",{count:"exact",head:true})
    .eq("human_status","human").is("assigned_agent_id",null);
  const onlineFree = (await listAgents()).some((a:any)=>a.id!==agent.id&&a.presence==="online"&&(a.feishu_open_id||a.password_hash));
  if (onlineFree && (qCount??0) <= 1) return;
}
await db.from("support_sessions").update({ assigned_agent_id: agent.id,
agent_no: agent.agent_no, assigned_at: new Date().toISOString() }).eq("id", next.id);
await db.from("support_messages").insert([
{ session_id: next.id, sender: "system", content: transferCopy(agent) },
{ session_id: next.id, sender: "agent", ...snapOf(agent), content: welcomeOf(agent) },
]);
if (feishuConfigured) await feishuNotify(`${atAgent(agent)} 排队会话 ${next.code} 已自动分配给你${agent.presence==="busy"?"（忙碌兜底分配）":""}（${ROLE_LABEL[roleOf(agent)]}工号${agent.agent_no}），请引用回复用户消息接待。`, next.id);
}
// ---------- 客服工单 ----------
const TICKET_TYPES: Record<string,string> = {
complaint:"投诉", refund:"退款", bug:"故障", account:"账号", payment:"支付", other:"其他"};
function ticketTypeOf(v: string) {
const map: Record<string,string> = {投诉:"complaint",退款:"refund",故障:"bug",账号:"account",支付:"payment",其他:"other",
complaint:"complaint",refund:"refund",bug:"bug",account:"account",payment:"payment",other:"other"};
return map[String(v||"").trim()] || "other";
}
function detectPriority(o: any) {
const text = `${o.title || ""} ${o.description || ""}`;
if (/紧急|马上|立刻|投诉|举报|退款|没到账|重复支付|封号|被盗|诈骗|安全/.test(text)
  || o.type === "complaint" || o.type === "refund") return "urgent";
return o.priority || "normal";
}
async function createTicket(o: any) {
const db = await getDb();
o.priority = detectPriority(o);
for (let i = 0; i < 5; i++) {
const d = new Date();
const no = `T-${d.getFullYear()}${String(d.getMonth()+1).padStart(2,"0")}${String(d.getDate()).padStart(2,"0")}-` +
[...crypto.getRandomValues(new Uint8Array(4))].map((n)=>"ABCDEFGHJKMNPQRSTUVWXYZ23456789"[n%31]).join("");
const { data, error } = await db.from("support_tickets").insert({
ticket_no: no, type: ticketTypeOf(o.type), title: clean(o.title,120) || "客服工单",
description: clean(o.description,1000), priority: o.priority || "normal",
source: o.source || "user", session_id: o.sessionId || null,
assigned_agent_id: o.assignedAgentId || null,
nickname: clean(o.nickname,30), contact: clean(o.contact,60),
contact_type: clean(o.contactType,20), contact_value: clean(o.contactValue,80),
sla_due_at: new Date(Date.now() + (o.priority === "urgent" || o.priority === "high" ? 30 : 240) * 60000).toISOString(),
created_by_open_id: o.createdByOpenId || null,
feishu_message_id: o.feishuMessageId || null,
}).select("*").single();
if (!error) return data;
if (o.feishuMessageId) { // 飞书重试去重
const { data: dup } = await db.from("support_tickets").select("*")
.eq("feishu_message_id", o.feishuMessageId).maybeSingle();
if (dup) return dup;
}
}
return null;
}
async function notifyTicket(t: any, agent: any) {
if (!feishuConfigured || !t) return;
await feishuNotify(`${atAgent(agent)} 【Aimely工单】${t.ticket_no} · ${TICKET_TYPES[t.type]||t.type} · ${t.title}` +
(t.description ? `\n${t.description}` : "") +
`\n状态：待处理。引用回复这条消息发「处理中」或「已解决 处理说明」即可更新，也可发「处理工单 ${t.ticket_no} 处理中/已解决 处理说明」，或在后台处理。`,
t.session_id || null, t.id);
}
// 自动建单: 访客消息命中投诉/退款等关键词, 同会话同类型只建一张未结工单
async function autoTicketFromMessage(sess: any, content: string) {
const rules: [RegExp,string,string][] = [
[/投诉|举报|态度差|骂人/, "complaint", "high"],
[/退款|退钱|没到账|重复支付|扣费/, "refund", "high"],
[/封号|封禁|登录不了|账号.*(丢|被盗)/, "account", "normal"],
[/闪退|打不开|报错|bug|故障|不能用/, "bug", "normal"],
];
for (const [re, type, priority] of rules) {
if (!re.test(content)) continue;
const { data: exist } = await (await getDb()).from("support_tickets").select("id,ticket_no")
.eq("session_id", sess.id).eq("type", type).in("status", ["open","processing"]).maybeSingle();
if (exist) return exist;
const agent = await sessionAgent(sess);
const t = await createTicket({ type, priority, source: "auto",
title: `${TICKET_TYPES[type]}：${content.slice(0,40)}`, description: content,
sessionId: sess.id, assignedAgentId: sess.assigned_agent_id || null,
nickname: sess.nickname, contact: sess.contact});
if (t) {
await (await getDb()).from("support_messages").insert({ session_id: sess.id, sender: "system",
content: `已为您生成工单 ${t.ticket_no}（${TICKET_TYPES[type]}），客服会跟进处理，请留意这里的回复。`});
await notifyTicket(t, agent);
}
return t;
}
return null;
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
human_status: "closed", closed_by: by, closed_at: new Date().toISOString(), rated_agent_id: sess.assigned_agent_id || null, rated_agent_no: sess.agent_no || null,
}).eq("id", sess.id);
const closingAgent = await sessionAgent(sess).catch(() => null);
const inviteMsgs: any[] = [
{ session_id: sess.id, sender: "agent", ...snapOf(closingAgent),
  content: REVIEW_INVITE },
];
if (durationText(sess)) inviteMsgs.push({ session_id: sess.id, sender: "system",
  content: `本次接待时长 ${durationText(sess)}。` });
await db.from("support_messages").insert(inviteMsgs);
const freed = await sessionAgent(sess).catch(() => null);
if (freed) await assignNextQueued(freed).catch(() => {});
return { ...sess, human_status: "closed", closed_by: by };
}
// 3分钟超时: 转人工后/用户发消息后, 客服3分钟没回复自动结束并提示双方
const HUMAN_TIMEOUT_MS = 3 * 60 * 1000;
async function checkHumanTimeout(sess: any) {
if (!sess || sess.human_status !== "human") return sess;
if (!inServiceHours()) { await enforceServiceHours(); return { ...sess, human_status: "closed", closed_by: "service_hours" }; }
const assignedAt = sess.assigned_at ? Date.parse(sess.assigned_at) : 0;
const lastVisitor = sess.last_visitor_at ? Date.parse(sess.last_visitor_at) : 0;
const lastAgent = sess.last_agent_at ? Date.parse(sess.last_agent_at) : 0;
// 客服已回复且用户没再发消息: 不超时(等用户)
if (lastAgent && lastAgent >= lastVisitor) return sess;
const base = Math.max(assignedAt, lastVisitor);
if (!base || Date.now() - base < HUMAN_TIMEOUT_MS) return sess;
const db = await getDb();
await db.from("support_sessions").update({
human_status: "closed", closed_by: "timeout", closed_at: new Date().toISOString(), rated_agent_id: sess.assigned_agent_id || null, rated_agent_no: sess.agent_no || null,
}).eq("id", sess.id).eq("human_status", "human");
await db.from("support_messages").insert({ session_id: sess.id, sender: "system",
content: `客服超过3分钟未回复，本次人工对话已自动结束。您可以重新转人工，或提交工单，客服看到会跟进处理。方便的话请为本次服务打个分哦。`});
if (feishuConfigured) {
const agent = await sessionAgent(sess);
await feishuSend(`${atAgent(agent)} 会话 ${sess.code} 超过3分钟未回复，已自动结束人工对话并提示用户重新转人工/提交工单。`).catch(() => {});
}
return { ...sess, human_status: "closed", closed_by: "timeout" };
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
if (feishuConfigured) await feishuSend(`绑定成功：${ROLE_LABEL[roleOf(target)]}工号${target.agent_no}。${roleOf(target)==="founder" ? "你可引用任意用户消息发「接入」直接接管会话，发「转接 工号」转给其他客服。" : "以后转人工会按在接量分配并 @ 你，引用回复用户消息即可接待；解决不了引用回复「转接 1314」转创始人。"}`).catch(() => {});
return json({ ok: true, matched: true, bind: true, agentNo: target.agent_no});
}
if (senderAgent) {
try { await (await getDb()).from("support_agents")
.update({ last_seen_at: new Date().toISOString()}).eq("id", senderAgent.id); } catch (_) {}
}

const presenceM = text.match(/^(上线|忙碌|下线)$/);
if (presenceM && senderAgent) {
const presence = { "上线": "online", "忙碌": "busy", "下线": "offline" }[presenceM[1]];
if(presence!=="offline"&&!inServiceHours()){if(feishuConfigured)await feishuSend("人工客服服务时间9:00-18:00，非时段不能上线，当前由小me接待。").catch(()=>{});return json({ok:true,matched:true,presence:"offline",serviceHours:false});}
await (await getDb()).from("support_agents").update({ presence,
last_seen_at: new Date().toISOString(), updated_at: new Date().toISOString() }).eq("id", senderAgent.id);
if (feishuConfigured) await feishuSend(`${ROLE_LABEL[roleOf(senderAgent)]}工号${senderAgent.agent_no} 状态已切换为${presenceM[1]}${presence === "online" ? "，开始接单" : presence === "busy" ? "，新会话不再分配给你" : "，用户转人工将排队/离线留言"}。`).catch(() => {});
if (presence !== "offline") await assignNextQueued({ ...senderAgent, presence }).catch(() => {});
return json({ ok: true, matched: true, presence });
}
if (/^快捷回复$/.test(text) && senderAgent) {
if (feishuConfigured) await feishuSend("快捷回复：引用用户消息回复「快捷1」到「快捷6」自动发送对应话术。\n" +
Object.entries(QUICK_REPLIES).map(([k,v]) => `快捷${k}：${v}`).join("\n")).catch(() => {});
return json({ ok: true, matched: true, quickList: true});
}
// 引用工单通知直接发「已解决/处理中 说明」: 按引用映射定位工单
const quotedStatus = text.match(/^(处理中|已解决|已关闭|待处理)(?:[\s:：，,]+([\s\S]*))?$/);
if (quotedStatus && ev.message.parent_id) {
const dbq = await getDb();
let { data: ref } = await dbq.from("support_feishu_refs").select("ticket_id,session_id")
.eq("feishu_message_id", ev.message.parent_id).maybeSingle();
let qt: any = null;
if (ref?.ticket_id) qt = (await dbq.from("support_tickets").select("*").eq("id", ref.ticket_id).maybeSingle()).data;
if (!qt) qt = (await dbq.from("support_tickets").select("*").eq("feishu_message_id", ev.message.parent_id).maybeSingle()).data;
if (qt) {
const agentsQ = await listAgents();
if ((!senderAgent || senderAgent.status !== "active") && agentsQ.some((a: any) => a.feishu_open_id)) {
if (feishuConfigured) await feishuSend("你还没绑定客服工号，不能处理工单。请先在后台生成绑定码，群里发「绑定客服 绑定码」。").catch(()=>{});
return json({ ok: true, matched: false, unbound: true});
}
if (senderAgent && !canAccessTicket(senderAgent, qt)) {
if (feishuConfigured) await feishuSend(`工单 ${qt.ticket_no} 由其他客服负责，见习客服不能处理。请负责人处理，或请主管以上/创始人介入。`).catch(()=>{});
return json({ ok: true, matched: false, forbidden: true});
}
const statusMapQ: Record<string,string> = {待处理:"open",处理中:"processing",已解决:"resolved",已关闭:"closed"};
const noteQ = (quotedStatus[2] || "").trim();
await dbq.from("support_tickets").update({ status: statusMapQ[quotedStatus[1]],
resolution: noteQ || qt.resolution,
assigned_agent_id: qt.assigned_agent_id || senderAgent?.id || null,
resolved_at: (quotedStatus[1] === "已解决" || quotedStatus[1] === "已关闭") ? new Date().toISOString() : null,
updated_at: new Date().toISOString()}).eq("id", qt.id);
await auditLog(senderAgent,"ticket_update","ticket",qt.ticket_no,{status:statusMapQ[quotedStatus[1]],via:"feishu"});
if (qt.session_id) await dbq.from("support_messages").insert({ session_id: qt.session_id, sender: "system",
content: `您的工单 ${qt.ticket_no} 状态更新为「${quotedStatus[1]}」${noteQ ? "："+noteQ : ""}`});
if (feishuConfigured) await feishuNotify(`工单 ${qt.ticket_no} 已更新为${quotedStatus[1]}。`, qt.session_id || null, qt.id);
return json({ ok: true, matched: true, ticketNo: qt.ticket_no, status: statusMapQ[quotedStatus[1]]});
}
}
// 工单命令(客服群): 建工单 投诉 标题|描述 / 处理工单 T-xxx 处理中|已解决 说明 / 工单状态 T-xxx
const ticketCmd = text.match(/^(建工单|工单)\s+(投诉|退款|故障|账号|支付|其他)\s+([\s\S]+)$/);
const ticketUpdate = text.match(/^处理工单\s+(T-[0-9]{8}-[A-Z0-9]{4})\s+(处理中|已解决|已关闭|待处理)\s*([\s\S]*)$/);
const ticketQuery = text.match(/^工单状态\s+(T-[0-9]{8}-[A-Z0-9]{4})$/);
if (ticketCmd || ticketUpdate || ticketQuery) {
const agents = await listAgents();
if ((!senderAgent || senderAgent.status !== "active") && agents.some((a: any) => a.feishu_open_id)) {
if (feishuConfigured) await feishuSend("你还没绑定客服工号，不能建/处理工单。请先在后台建工号生成绑定码，群里发「绑定客服 绑定码」。").catch(()=>{});
return json({ ok: true, matched: false, unbound: true});
}
const db = await getDb();
if (ticketCmd) {
const [title, ...rest] = ticketCmd[3].split(/[|｜]/);
const t = await createTicket({ type: ticketCmd[2], source: "feishu",
title: title.trim(), description: rest.join("|").trim(),
assignedAgentId: senderAgent?.id || null, createdByOpenId: senderOpenId || null,
feishuMessageId: ev.message.message_id || null,
nickname: senderAgent ? `工号${senderAgent.agent_no}` : "客服群"});
if (feishuConfigured) await feishuSend(t
? `工单已建：${t.ticket_no} · ${TICKET_TYPES[t.type]} · ${t.title}，状态待处理，后台可查看。`
: "工单创建失败，请稍后再试。").catch(()=>{});
return json({ ok: true, matched: true, ticketNo: t?.ticket_no || null});
}
const no = (ticketUpdate || ticketQuery)![1];
const { data: t } = await db.from("support_tickets").select("*").eq("ticket_no", no).maybeSingle();
if (!t) {
if (feishuConfigured) await feishuSend(`没找到工单 ${no}。`).catch(()=>{});
return json({ ok: true, matched: false});
}
if (!canAccessTicket(senderAgent, t) && senderAgent) {
if (feishuConfigured) await feishuSend(`工单 ${no} 由其他客服负责，见习客服不能查看/处理。请负责人处理，或请主管以上/创始人（工号 1314）介入。`).catch(()=>{});
return json({ ok: true, matched: false, forbidden: true});
}
if (ticketQuery) {
if (feishuConfigured) await feishuSend(`工单 ${t.ticket_no} · ${TICKET_TYPES[t.type]} · ${t.title}，状态：${{open:"待处理",processing:"处理中",resolved:"已解决",closed:"已关闭"}[t.status] || t.status}${t.resolution ? "，处理说明："+t.resolution : ""}`).catch(()=>{});
return json({ ok: true, matched: true, ticketNo: no, status: t.status});
}
const statusMap: Record<string,string> = {待处理:"open",处理中:"processing",已解决:"resolved",已关闭:"closed"};
const newStatus = statusMap[ticketUpdate![2]];
await db.from("support_tickets").update({ status: newStatus,
resolution: ticketUpdate![3].trim() || t.resolution,
assigned_agent_id: t.assigned_agent_id || senderAgent?.id || null,
resolved_at: (newStatus === "resolved" || newStatus === "closed") ? new Date().toISOString() : null,
updated_at: new Date().toISOString()}).eq("id", t.id);
await auditLog(senderAgent,"ticket_update","ticket",no,{status:newStatus,via:"feishu"});
if (t.session_id) await db.from("support_messages").insert({ session_id: t.session_id, sender: "system",
content: `您的工单 ${no} 状态更新为「${ticketUpdate![2]}」${ticketUpdate![3].trim() ? "："+ticketUpdate![3].trim() : ""}`});
if (feishuConfigured) await feishuSend(`工单 ${no} 已更新为${ticketUpdate![2]}。`).catch(()=>{});
return json({ ok: true, matched: true, ticketNo: no, status: newStatus});
}

// 定位会话: 1) #S-XXXXXX 前缀 2) 引用回复机器人消息 (parent_id)
let sess: any = null, reply = text;
const m = text.match(/^#(S-[A-Z0-9]{6})\s*([\s\S]*)$/);
if (m) {
reply = m[2].trim();
sess = (await (await getDb()).from("support_sessions").select("*").eq("code", m[1]).maybeSingle()).data;
} else if (ev.message.parent_id) {
const dbL = await getDb();
const { data: orig} = await dbL.from("support_messages")
.select("session_id").eq("feishu_message_id", ev.message.parent_id).maybeSingle();
let sid = orig?.session_id || null;
if (!sid) {
const { data: ref } = await dbL.from("support_feishu_refs").select("session_id,ticket_id")
.eq("feishu_message_id", ev.message.parent_id).maybeSingle();
sid = ref?.session_id || null;
if (!sid && ref?.ticket_id) {
const { data: tk } = await dbL.from("support_tickets").select("session_id").eq("id", ref.ticket_id).maybeSingle();
sid = tk?.session_id || null;
}
}
if (sid) sess = (await dbL.from("support_sessions").select("*").eq("id", sid).maybeSingle()).data;
}
// 只有创始人且未绑定时: 群里引用回复者按创始人兜底认领(绑定后自动切回按 open_id 认人)
if (sess && !senderAgent) {
const agentsF = await listAgents();
if (!agentsF.some((a: any) => a.feishu_open_id)) {
senderAgent = agentsF.find((a: any) => roleOf(a) === "founder") || null;
}
}
// 已有客服完成绑定后, 未绑定/已停用成员不能冒充客服回复或结束会话
if (sess && (!senderAgent || senderAgent.status !== "active")) {
const agents = await listAgents();
if (agents.some((a: any) => a.feishu_open_id)) {
if (feishuConfigured) await feishuSend("你还没绑定客服工号，回复不会送达用户。请让管理员在后台为你建工号并生成绑定码，在群里发「绑定客服 绑定码」完成绑定。").catch(() => {});
return json({ ok: true, matched: false, unbound: true});
}
}
if (sess && senderAgent && !inServiceHours()) {
if (feishuConfigured) await feishuSend("人工客服服务时间9:00-18:00，非时段不能认领/接入/回复/结束会话，当前由小me接待，留言与工单工作时间优先处理。").catch(()=>{});
return json({ok:true,matched:true,serviceHours:false});
}
if (sess && senderAgent && senderAgent.presence === "offline") {
if (feishuConfigured) await feishuSend("你已下线，不能认领/接入/回复/结束会话。在线优先分配，忙碌兜底分配，下线不分配。").catch(()=>{});
return json({ok:true,matched:true,presence:"offline"});
}
// 接入/接管: 总经理/主管可直接接入任意会话; 见习客服只能认领未分配会话
if (sess && senderAgent && /^(接入|接管|我来处理)$/.test(reply)) {
if (sess.human_status === "closed") {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已结束，不能接入。用户重新转人工后会生成新接待。`).catch(() => {});
return json({ ok: true, matched: true, closed: true});
}
if (sess.human_status === "human" && sess.assigned_agent_id === senderAgent.id) {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已由你（${ROLE_LABEL[roleOf(senderAgent)]}工号${senderAgent.agent_no}）接待，不能重复接起。直接引用回复用户消息即可。`).catch(() => {});
return json({ ok: true, matched: false, alreadyAssigned: true});
}
await listAgents();
if (!canTakeoverSession(senderAgent, sess)) {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已由工号 ${sess.agent_no || "-"} 接待，强行接入必须比当前客服等级高（主管起）。解决不了请负责人引用回复「转接 1314」转创始人。`).catch(() => {});
return json({ ok: true, matched: false, forbidden: true});
}
const prevNo = sess.agent_no;
const prevAgent = sess.assigned_agent_id && sess.assigned_agent_id !== senderAgent.id
  ? await sessionAgent(sess) : null;
const db2 = await getDb();
await db2.from("support_sessions").update({
human_status: "human", assigned_agent_id: senderAgent.id,
agent_no: senderAgent.agent_no, assigned_at: new Date().toISOString(),
closed_by: null, closed_at: null,
}).eq("id", sess.id);
await db2.from("support_messages").insert([
{ session_id: sess.id, sender: "system",
  content: transferCopy(senderAgent) },
{ session_id: sess.id, sender: "agent", ...snapOf(senderAgent),
  content: prevAgent ? TAKEOVER_APOLOGY : welcomeOf(senderAgent) },
]);
if (feishuConfigured) await feishuSend(`${atAgent(senderAgent)} 会话 ${sess.code} 已由${ROLE_LABEL[roleOf(senderAgent)]}工号 ${senderAgent.agent_no} 接入${prevNo && prevNo !== senderAgent.agent_no ? "（原工号 "+prevNo+"）" : ""}，引用回复用户消息即可接待。`).catch(() => {});
if (feishuConfigured && prevAgent) await feishuSend(`${atAgent(prevAgent)} 【强行接入提醒】会话 ${sess.code} 已被${ROLE_LABEL[roleOf(senderAgent)]}工号 ${senderAgent.agent_no} 强行接入，你已退出本次接待，请立即停止回复该用户（回复会被系统拦截、不会送达），后续由接入人全权处理。`).catch(() => {});
await auditLog(senderAgent,"session_takeover","session",sess.code,{fromAgentNo:prevNo,via:"feishu"});
return json({ ok: true, matched: true, takenOver: true, agentNo: senderAgent.agent_no});
}
// 转接: 引用回复「转接 工号」; 见习客服只能转自己/未分配会话, 总经理/主管可转任意
const transferM = sess && senderAgent ? reply.match(/^转接\s*(\d{4,6})$/) : null;
if (sess && senderAgent && transferM) {
if (sess.human_status === "closed") {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已结束，不能转接。`).catch(() => {});
return json({ ok: true, matched: true, closed: true});
}
if (!canTransferSession(senderAgent, sess)) {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已由工号 ${sess.agent_no || "-"} 接待，你不能转接他人会话（主管起可转任意会话）。`).catch(() => {});
return json({ ok: true, matched: false, forbidden: true});
}
const agents2 = await listAgents();
const target = agents2.find((a: any) => a.agent_no === transferM[1]);
if (target && rankOf(target) <= rankOf(senderAgent)) {
if (feishuConfigured) await feishuSend(`转接失败：不能同级或向下转接，只能转接比自己等级高的客服。`).catch(() => {});
return json({ ok: true, matched: false, forbidden: true});
}
if (!target || !(target.feishu_open_id || target.password_hash)) {
if (feishuConfigured) await feishuSend(`转接失败：工号 ${transferM[1]} 不存在、已停用或还没绑定飞书/设置后台密码。`).catch(() => {});
return json({ ok: true, matched: false});
}
const db3 = await getDb();
await db3.from("support_sessions").update({
human_status: "human", assigned_agent_id: target.id, agent_no: target.agent_no,
assigned_at: new Date().toISOString(), closed_by: null, closed_at: null,
}).eq("id", sess.id);
await db3.from("support_messages").insert([
{ session_id: sess.id, sender: "system",
  content: transferringCopy(target) },
{ session_id: sess.id, sender: "agent", ...snapOf(target), content: welcomeOf(target) },
]);
if (feishuConfigured) await feishuSend(`${atAgent(target)} 会话 ${sess.code} 已转接给你（${ROLE_LABEL[roleOf(target)]}工号 ${target.agent_no}），请引用回复用户消息接待。`).catch(() => {});
await auditLog(senderAgent,"session_transfer","session",sess.code,{toAgentNo:target.agent_no,via:"feishu"});
return json({ ok: true, matched: true, transferred: true, agentNo: target.agent_no});
}
// 质检旁听只看不回: 非本人会话回复/结束须主管起(结束任意)或本人
if (sess && senderAgent && !canReplySession(senderAgent, sess) && !/^(结束对话|结束人工|结束接待)$/.test(reply)) {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已由工号 ${sess.agent_no || "-"} 接待，你的回复不会送达用户。若已被创始人/主管以上接入，请不要再回复；解决不了请负责人引用回复「转接 1314」，或请总经理引用回复「接入」。`).catch(() => {});
return json({ ok: true, matched: false, forbidden: true});
}
if (sess && /^(结束对话|结束人工|结束接待)$/.test(reply)) {
if (senderAgent && !canCloseSession(senderAgent,sess)) {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 由工号 ${sess.agent_no||"-"} 接待，你不能结束他人会话（主管起可结束任意会话）。`).catch(()=>{});
return json({ ok:true, matched:false, forbidden:true }); }
await auditLog(senderAgent,"session_close","session",sess.code,{via:"feishu"});
await closeHuman(sess, "agent");
if (feishuConfigured) await feishuSend(`<at user_id="all">所有人</at> 会话 ${sess.code} 已由客服结束（接待时长 ${durationText(sess) || "-"}），用户端正在邀请评分。`).catch(() => {});
return json({ ok: true, matched: true, closed: true});
}
if (sess && sess.human_status === "closed") {
if (feishuConfigured) await feishuSend(`会话 ${sess.code} 已结束，回复不会送达用户。`).catch(() => {});
return json({ ok: true, matched: true, closed: true});
}
if (!sess ||!reply) {
// 群里普通聊天不刷屏: 只有明确想回复访客(引用了消息/用了#S-编号)却没对上才提示
const attempted = !!m || !!ev.message.parent_id;
if (attempted && feishuConfigured) {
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
content: transferCopy(senderAgent),
});
}
const quickM = reply.match(/^\/?快捷([1-6])$/);
if (quickM) reply = QUICK_REPLIES[quickM[1]];
reply = maskSensitive(reply).text;
const { error: insErr } = await (await getDb()).from("support_messages").insert({
session_id: sess.id, sender: "agent", content: reply.slice(0, 1000),
feishu_message_id: ev.message.message_id || null,
...(senderAgent ? snapOf(senderAgent) : { agent_id: sess.assigned_agent_id || null, agent_no: sess.agent_no || null, agent_role: null }),
});
if (insErr) return json({ ok: true, matched: true, deduped: true}); // 唯一索引拦并发重试
await (await getDb()).from("support_sessions").update({ last_agent_at: new Date().toISOString()}).eq("id", sess.id);
return json({ ok: true, matched: true});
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


// 未处理超时: 超 SLA 机器人紧急通知飞书(@所有人), 每单只升级一次
async function escalateOverdueTickets() {
const db = await getDb();
const { data } = await db.from("support_tickets").select("*")
.in("status", ["open","processing"]).is("escalated_at", null)
.lt("sla_due_at", new Date().toISOString()).limit(20);
let n = 0;
for (const t of data ?? []) {
await db.from("support_tickets").update({
escalated_at: new Date().toISOString(), priority: "urgent",
updated_at: new Date().toISOString()}).eq("id", t.id);
if (feishuConfigured) await feishuSend(
`<at user_id="all">所有人</at> 【Aimely工单超时紧急】${t.ticket_no} · ${TICKET_TYPES[t.type]||t.type} · ${t.title} 已超处理时限仍未处理，请立即跟进。联系方式：${t.contact_type || ""} ${t.contact_value || t.contact || "无"}。后台可查看处理。`).catch(()=>{});
await auditLog(senderAgent,"ticket_update","ticket",no,{status:newStatus,via:"feishu"});
if (t.session_id) await db.from("support_messages").insert({ session_id: t.session_id, sender: "system",
content: `您的工单 ${t.ticket_no} 已超时未处理，我们已紧急提醒客服跟进，抱歉让您久等了。`});
n++;
}
return n;
}
async function requireAdmin(req: Request) {
const auth = req.headers.get("Authorization") || "";
const token = auth.replace(/^Bearer\s+/i, "");
if (!token) return null;
try {
const { createClient } = await import("jsr:@supabase/supabase-js@2");
const uc = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!,
{ global: { headers: { Authorization: auth } } });
const { data } = await uc.auth.getUser();
if (!data?.user?.email) return null;
const { data: adm } = await (await getDb()).from("admins").select("email")
.ilike("email", data.user.email).maybeSingle();
return adm ? data.user : null;
} catch (_) { return null; }
}
// ---------- 独立客服后台(网页/App共用): 工号+密码登录, 服务端权限校验 ----------
const agentPublic = (a:any)=>a?{id:a.id,agentNo:a.agent_no,displayName:a.display_name,role:roleOf(a),roleLabel:ROLE_LABEL[roleOf(a)]||roleOf(a),avatar:avatarOf(a),avatarVersion:a.avatar_version||0,customAvatar:!!a.avatar_url,plate:ROLE_PLATE[roleOf(a)]||'',canManage:isManager(a),rank:rankOf(a),permissions:ROLE_PERMS[roleOf(a)]||{},compensationDays:ROLE_QUOTA[roleOf(a)]??null,plateColor:ROLE_COLOR[roleOf(a)]||'#64748b',groupKey:a.group_key||'default',presence:a.presence||"online",accepting:a.accepting,status:a.status,maxConcurrent:a.max_concurrent}:null;
const rolesPublic=()=>ROLE_CONFIG.map((r:any)=>({key:r.role_key,label:r.label,rank:r.rank,avatar:String(r.avatar||'').replace(/_v[23]\.png$/,'_v4.png'),plate:r.plate,plateColor:r.plate_color,canManage:!!r.can_manage,isFounder:!!r.is_founder,permissions:r.permissions||{},compensationDays:r.compensation_days}));
async function consoleAgent(req:Request){
 const token=(req.headers.get("Authorization")||"").replace(/^Bearer\s+/i,"").trim();
 if(!token) return null;
 const db=await getDb();
 const {data:s}=await db.from("support_agent_sessions").select("*").eq("token_hash",await sha256(token)).maybeSingle();
 if(!s||Date.parse(s.expires_at)<Date.now()) return null;
 const {data:a}=await db.from("support_agents").select("*").eq("id",s.agent_id).maybeSingle();
 if(!a||a.status!=="active") return null;
 db.from("support_agent_sessions").update({last_seen_at:new Date().toISOString()}).eq("token_hash",s.token_hash).then(()=>{});
 return a;
}
async function handleConsole(req:Request,path:string):Promise<Response>{
 const db=await getDb();
 if(path==="/console/login"&&req.method==="POST"){
  const b=await req.json().catch(()=>({}));
  const no=clean(b.agentNo,10), pw=String(b.password||"");
  const {data:a}=await db.from("support_agents").select("*").eq("agent_no",no).maybeSingle();
  if(!a||a.status!=="active"||!a.password_hash) return json({error:"工号不存在、已停用，或还没设置后台密码（请管理员在后台设置）"},401);
  if(await sha256((a.password_salt||"")+pw)!==a.password_hash) return json({error:"工号或密码不对"},401);
  const token=crypto.randomUUID()+crypto.randomUUID();
  await db.from("support_agent_sessions").insert({token_hash:await sha256(token),agent_id:a.id,expires_at:new Date(Date.now()+7*86400000).toISOString()});
  const pres="offline"; // 登录默认下线, 时段内手动上线接单await db.from("support_agents").update({presence:pres,last_seen_at:new Date().toISOString(),updated_at:new Date().toISOString()}).eq("id",a.id);
  return json({ok:true,token,agent:agentPublic({...a,presence:pres}),roles:rolesPublic(),quickReplies:QUICK_REPLIES,serviceHours:inServiceHours()});
 }
 const me=await consoleAgent(req);
 if(!me) return json({error:"登录已失效，请重新登录"},401);
 const b=req.method==="POST"?await req.json().catch(()=>({})):{};
 if(path==="/console/me"){await enforceServiceHours();return json({ok:true,agent:agentPublic(inServiceHours()?me:{...me,presence:"offline"}),roles:rolesPublic(),quickReplies:QUICK_REPLIES,serviceHours:inServiceHours()});}
 if(path==="/console/logout"&&req.method==="POST"){
  const token=(req.headers.get("Authorization")||"").replace(/^Bearer\s+/i,"").trim();
  await db.from("support_agent_sessions").delete().eq("token_hash",await sha256(token));
  return json({ok:true});
 }
 if(path==="/console/presence"&&req.method==="POST"){
  const p=["online","busy","offline"].includes(b.presence)?b.presence:null;
  if(!p) return json({error:"状态不对"},400);
  if(p!=="offline"&&!inServiceHours()) return json({error:"人工客服服务时间9:00-18:00，非时段不能上线/忙碌，只能下线，当前由小me接待",serviceHours:false},403);
  await db.from("support_agents").update({presence:p,last_seen_at:new Date().toISOString(),updated_at:new Date().toISOString()}).eq("id",me.id);
  if(p!=="offline") await assignNextQueued({...me,presence:p}).catch(()=>{});
  return json({ok:true,presence:p});
 }
 if(path==="/console/heartbeat"&&req.method==="POST"){
  if(!inServiceHours()){await db.from("support_agents").update({presence:"offline",last_seen_at:new Date().toISOString()}).eq("id",me.id);return json({ok:true,presence:"offline",serviceHours:false});}
  await db.from("support_agents").update({last_seen_at:new Date().toISOString()}).eq("id",me.id);
  return json({ok:true,presence:me.presence||"offline",serviceHours:true});
 }
 if(path==="/console/avatar"&&req.method==="POST"){
  const avatar=String(b.avatar||"");
  if(avatar && (!/^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(avatar)||avatar.length>400000))
    return json({error:"头像格式不对或太大了，请换一张图片再试"},400);
  const {data:upd,error}=await db.from("support_agents").update({
    avatar_url:avatar||null,avatar_version:(me.avatar_version||0)+1,
    avatar_updated_at:new Date().toISOString(),updated_at:new Date().toISOString()})
    .eq("id",me.id).select("*").single();
  if(error) return json({error:"头像保存失败，请重试"},500);
  await auditLog(me,"agent_avatar_change","agent",me.agent_no,{custom:!!avatar,version:upd.avatar_version});
  return json({ok:true,agent:agentPublic(upd)});
 }
 if(path==="/console/agents"){
  const all=await listAgents();
  const visible=all.filter((a:any)=>a.id===me.id||rankOf(a)>rankOf(me)||
    (rankOf(me)===4&&sameGroup(me,a.id))||(rankOf(me)===6&&rankOf(a)<=4)||roleOf(me)==="founder");
  return json({ok:true,agents:visible.map(agentPublic),
    transferTargets:all.filter((a:any)=>rankOf(a)>rankOf(me)&&a.presence==="online").map(agentPublic)});
 }
 if(path==="/console/sessions"){
  let {data}=await db.from("support_sessions").select("*").in("human_status",["human","closed"]).order("created_at",{ascending:false}).limit(200);
  const out:any[]=[];
  for(let s of data??[]){
   if(s.human_status==="human") s=await checkHumanTimeout(s);
   await listAgents(); const visible=canAccessSession(me,s);
   if(!visible) continue;
   const {data:last}=await db.from("support_messages").select("content,sender,created_at").eq("session_id",s.id).order("id",{ascending:false}).limit(1).maybeSingle();
   out.push({code:s.code,nickname:s.nickname,contact:s.contact,humanStatus:s.human_status,agentNo:s.agent_no,assignedAgentId:s.assigned_agent_id,mine:s.assigned_agent_id===me.id,queue:!s.assigned_agent_id&&s.human_status==="human",createdAt:s.created_at,assignedAt:s.assigned_at,closedBy:s.closed_by,closedAt:s.closed_at,rating:s.rating,ratingComment:s.rating_comment==="__skipped__"?"":s.rating_comment,lastVisitorAt:s.last_visitor_at,lastAgentAt:s.last_agent_at,lastMessage:last?.content||"",duration:s.human_status==="human"?durationText(s):null,timeoutInSec:s.human_status==="human"&&s.last_visitor_at&&(!s.last_agent_at||Date.parse(s.last_agent_at)<Date.parse(s.last_visitor_at))?Math.max(0,180-Math.round((Date.now()-Math.max(Date.parse(s.assigned_at||s.last_visitor_at),Date.parse(s.last_visitor_at)))/1000)):null});
  }
  return json({ok:true,sessions:out});
 }
 const sessByCode=async(code:string)=>{
  const {data}=await db.from("support_sessions").select("*").eq("code",clean(code,20)).maybeSingle();
  return data?await checkHumanTimeout(data):null;
 };
 if(path==="/console/session"){
  const u=new URL(req.url); const s=await sessByCode(u.searchParams.get("code")||"");
  if(!s) return json({error:"没找到会话"},404);
  if(!canAccessSession(me,s)) return json({error:"这个会话由其他客服接待，你无权查看"},403);
  const {data:msgs}=await db.from("support_messages").select("id,sender,content,created_at,agent_id,agent_no,agent_role").eq("session_id",s.id).order("id").limit(500);
  const {data:note}=await db.from("support_customer_notes").select("*").eq("session_id",s.id).maybeSingle();
  const amap=new Map((await listAgents()).map((a:any)=>[a.id,a]));
  return json({ok:true,session:{code:s.code,nickname:s.nickname,contact:s.contact,humanStatus:s.human_status,agentNo:s.agent_no,mine:s.assigned_agent_id===me.id,assignedAgentId:s.assigned_agent_id,canReply:canReplySession(me,s),canTakeover:canTakeoverSession(me,s),canTransfer:canTransferSession(me,s),canClose:canCloseSession(me,s),qualityView:s.human_status!=="closed"&&!!s.assigned_agent_id&&s.assigned_agent_id!==me.id,closedBy:s.closed_by,closedAt:s.closed_at,customerNote:{tags:note?.tags||[],remark:note?.remark||''},rating:s.rating,closedBy:s.closed_by,duration:durationText(s)},messages:(msgs??[]).map((m:any)=>{const ma=amap.get(m.agent_id);return {...m,agentNo:m.agent_no||ma?.agent_no||null,agentRole:m.agent_role||(ma?roleOf(ma):null),agentAvatar:ma?avatarOf(ma):null,agentAvatarVersion:ma?.avatar_version||0};})});
 }
 if(path==="/console/reply"&&req.method==="POST"){
  if(!inServiceHours()){await enforceServiceHours();return json({error:"人工客服服务时间9:00-18:00，非时段不能认领/接入/回复/结束会话，当前由小me接待",serviceHours:false},403);}
  const s=await sessByCode(b.code||""); if(!s) return json({error:"没找到会话"},404);
  if(s.human_status==="closed") return json({error:"会话已结束，不能回复"},409);
  if(!canReplySession(me,s)) return json({error:"这个会话由其他客服接待，你只能质检旁听，回复不会送达"},403);
  if(me.presence==="offline") return json({error:"你已下线，不能认领或回复会话，请先切到在线接单",presence:"offline"},403);
  let content=clean(b.content,1000);
  const q=content.match(/^\/?快捷([1-6])$/); if(q) content=QUICK_REPLIES[q[1]];
  content=maskSensitive(content).text; if(!content) return json({error:"消息不能为空"},400);
  if(!s.assigned_agent_id){
   await db.from("support_sessions").update({assigned_agent_id:me.id,agent_no:me.agent_no,assigned_at:new Date().toISOString(),human_status:"human"}).eq("id",s.id);
   await db.from("support_messages").insert({session_id:s.id,sender:"system",content:transferCopy(me)});
  }
  const {data:msg,error}=await db.from("support_messages").insert({session_id:s.id,sender:"agent",content,...snapOf(me)}).select("id,created_at").single();
  if(error) return json({error:"发送失败"},500);
  await db.from("support_sessions").update({last_agent_at:new Date().toISOString()}).eq("id",s.id);
  return json({ok:true,id:msg.id});
 }
 if(path==="/console/takeover"&&req.method==="POST"){
  if(!inServiceHours()){await enforceServiceHours();return json({error:"人工客服服务时间9:00-18:00，非时段不能认领/接入/回复/结束会话，当前由小me接待",serviceHours:false},403);}
  const s=await sessByCode(b.code||""); if(!s) return json({error:"没找到会话"},404);
  if(s.human_status==="closed") return json({error:"会话已结束，不能接入"},409);
  if(s.assigned_agent_id===me.id) return json({error:"这个会话已经由你接待"},409);
  if(me.presence==="offline") return json({error:"下线不能接入会话，在线/忙碌可接入",presence:"offline"},403);
  await listAgents(); if(!canTakeoverSession(me,s)) return json({error:"强行接入必须比当前接待客服等级高（主管起），同级或低级不能接入"},403);
  const prev=s.assigned_agent_id?await sessionAgent(s):null;
  await db.from("support_sessions").update({human_status:"human",assigned_agent_id:me.id,agent_no:me.agent_no,assigned_at:new Date().toISOString(),closed_by:null,closed_at:null}).eq("id",s.id);
  await db.from("support_messages").insert([{session_id:s.id,sender:"system",content:transferCopy(me)},{session_id:s.id,sender:"agent",...snapOf(me),content:prev?TAKEOVER_APOLOGY:welcomeOf(me)}]);
  if(feishuConfigured&&prev) await feishuSend(`${atAgent(prev)} 【强行接入提醒】会话 ${s.code} 已被${ROLE_LABEL[roleOf(me)]}工号 ${me.agent_no} 在客服后台接入，请停止回复该用户。`).catch(()=>{});
  await auditLog(me,"session_takeover","session",s.code,{fromAgentNo:prev?.agent_no||null});
  return json({ok:true});
 }
 if(path==="/console/transfer"&&req.method==="POST"){
  if(!inServiceHours()){await enforceServiceHours();return json({error:"人工客服服务时间9:00-18:00，非时段不能认领/接入/回复/结束会话，当前由小me接待",serviceHours:false},403);}
  const s=await sessByCode(b.code||""); if(!s) return json({error:"没找到会话"},404);
  if(s.human_status==="closed") return json({error:"会话已结束，不能转接"},409);
  if(!canTransferSession(me,s)) return json({error:"你不能转接他人会话（主管起可转任意会话）"},403);
  const target=(await listAgents()).find((a:any)=>a.agent_no===clean(b.agentNo,10));
  if(!target) return json({error:"目标工号不存在或已停用"},400);
  if(rankOf(target)<=rankOf(me)) return json({error:"不能同级或向下转接，只能转接比自己等级高的客服"},403);
  if(target.presence==="offline") return json({error:"转接目标已下线不能分配，请转给在线/忙碌客服"},403);
  if(s.assigned_agent_id&&s.assigned_agent_id!==me.id&&rankOf(target)<=(AGENT_RANK[s.assigned_agent_id]||1))
   return json({error:"转接目标等级必须高于当前接待客服"},403);
  await db.from("support_sessions").update({human_status:"human",assigned_agent_id:target.id,agent_no:target.agent_no,assigned_at:new Date().toISOString(),closed_by:null,closed_at:null}).eq("id",s.id);
  await db.from("support_messages").insert([{session_id:s.id,sender:"system",content:transferringCopy(target)},{session_id:s.id,sender:"agent",...snapOf(target),content:welcomeOf(target)}]);
  if(feishuConfigured) await feishuSend(`${atAgent(target)} 会话 ${s.code} 已在客服后台转接给你（${ROLE_LABEL[roleOf(target)]}工号 ${target.agent_no}），请在客服后台或引用回复接待。`).catch(()=>{});
  await auditLog(me,"session_transfer","session",s.code,{toAgentNo:target.agent_no});
  return json({ok:true,agentNo:target.agent_no});
 }
 if(path==="/console/close"&&req.method==="POST"){
  if(!inServiceHours()){await enforceServiceHours();return json({error:"人工客服服务时间9:00-18:00，非时段不能认领/接入/回复/结束会话，当前由小me接待",serviceHours:false},403);}
  const s=await sessByCode(b.code||""); if(!s) return json({error:"没找到会话"},404);
  if(me.presence==="offline") return json({error:"你已下线，不能结束会话，请先切到在线接单或忙碌处理现有会话",presence:"offline"},403);
  if(!canCloseSession(me,s)) return json({error:"你不能结束他人会话（主管起可结束任意会话）"},403);
  await auditLog(me,"session_close","session",s.code,{});
  await closeHuman(s,"agent");
  if(feishuConfigured) await feishuSend(`会话 ${s.code} 已由${ROLE_LABEL[roleOf(me)]}工号 ${me.agent_no} 在客服后台结束，用户端正在邀请评分。`).catch(()=>{});
  return json({ok:true});
 }
 if(path==="/console/tickets"){
  const {data}=await db.from("support_tickets").select("*").order("created_at",{ascending:false}).limit(200);
  const amap=new Map((await listAgents()).map((a:any)=>[a.id,a.agent_no]));
  return json({ok:true,tickets:(data??[]).filter((t:any)=>canAccessTicket(me,t)).map((t:any)=>({ticketNo:t.ticket_no,type:t.type,title:t.title,description:t.description,status:t.status,priority:t.priority,source:t.source,nickname:t.nickname,contact:t.contact,contactType:t.contact_type,contactValue:t.contact_value,resolution:t.resolution,assignedAgentNo:amap.get(t.assigned_agent_id)||null,lockedByNo:amap.get(t.locked_by)||null,lockedAt:t.locked_at,createdAt:t.created_at,slaDueAt:t.sla_due_at,overdue:["open","processing"].includes(t.status)&&t.sla_due_at&&Date.parse(t.sla_due_at)<Date.now()}))});
 }
 if(path==="/console/ticket/update"&&req.method==="POST"){
  const {data:t}=await db.from("support_tickets").select("*").eq("ticket_no",clean(b.ticketNo,30)).maybeSingle();
  if(!t) return json({error:"没找到工单"},404);
  if(!canAccessTicket(me,t)) return json({error:"这个工单由其他客服负责"},403);
  const status=["open","processing","resolved","closed"].includes(b.status)?b.status:null;
  if(!status) return json({error:"状态不对"},400);
  const FLOW:Record<string,string[]>={open:["processing","resolved","closed"],processing:["resolved","closed"],resolved:["closed"],closed:[]};
  if(!(FLOW[t.status]||[]).includes(status)) return json({error:t.status==="closed"?"工单已关闭，是终态，不能再变更状态":t.status==="resolved"?"工单已解决，只能关闭，不能退回处理中":"工单当前状态不能这样变更"},409);
  if(t.locked_by&&t.locked_by!==me.id&&rankOf(me)<4) return json({error:"工单已被其他客服锁定处理"},409);
  const note=clean(b.resolution,1000);
  await auditLog(me,"ticket_update","ticket",t.ticket_no,{status});
  await db.from("support_tickets").update({status,resolution:note||t.resolution,assigned_agent_id:t.assigned_agent_id||me.id,first_response_at:t.first_response_at||new Date().toISOString(),resolved_at:["resolved","closed"].includes(status)?new Date().toISOString():null,updated_at:new Date().toISOString()}).eq("id",t.id);
  if(t.session_id) await db.from("support_messages").insert({session_id:t.session_id,sender:"system",content:`您的工单 ${t.ticket_no} 状态更新为「${{open:"待处理",processing:"处理中",resolved:"已解决",closed:"已关闭"}[status]}」${note?"："+note:""}`});
  return json({ok:true});
 }
 if(path==="/console/customer-note"&&req.method==="POST"){
  if(rankOf(me)<2) return json({error:"见习客服不能打标签/设备注，专员起可用"},403);
  const s=await sessByCode(b.code||""); if(!s) return json({error:"没找到会话"},404);
  if(!canAccessSession(me,s)) return json({error:"无权查看该客户"},403);
  const tags=Array.isArray(b.tags)?b.tags.map((x:any)=>clean(x,20)).filter(Boolean).slice(0,10):[];
  const remark=clean(b.remark,500);
  const {error}=await db.from("support_customer_notes").upsert({session_id:s.id,tags,remark,updated_by:me.id,updated_at:new Date().toISOString()});
  if(error) return json({error:"保存失败"},500);
  await auditLog(me,"customer_note","session",s.code,{tags});
  return json({ok:true,tags,remark});
 }
 if(path==="/console/ticket/claim"&&req.method==="POST"){
  await listAgents();
  const {data:t}=await db.from("support_tickets").select("*").eq("ticket_no",clean(b.ticketNo,30)).maybeSingle();
  if(!t) return json({error:"没找到工单"},404);
  if(!canAccessTicket(me,t)) return json({error:"该工单不在你的处理范围内"},403);
  if(!["open","processing"].includes(t.status)) return json({error:t.status==="closed"?"工单已关闭，是终态，不能再认领":"工单已解决，不能再认领，只能关闭"},409);
  if(t.locked_by&&t.locked_by!==me.id&&rankOf(me)<4) return json({error:"工单已被其他客服锁定"},409);
  await db.from("support_tickets").update({assigned_agent_id:t.assigned_agent_id||me.id,locked_by:me.id,locked_at:new Date().toISOString(),status:t.status==="open"?"processing":t.status,updated_at:new Date().toISOString()}).eq("id",t.id);
  await auditLog(me,"ticket_claim","ticket",t.ticket_no,{});
  return json({ok:true});
 }
 if(path==="/console/compensate"&&req.method==="POST"){
  // 投诉受理/退款/补天数: 高级专员起, 单次额度按等级配置
  if(rankOf(me)<3) return json({error:"见习/专员不能处理投诉退款补天数，高级专员起可用"},403);
  const days=Math.floor(Number(b.days)||0), quota=ROLE_QUOTA[roleOf(me)];
  if(days<1) return json({error:"天数不对"},400);
  if(quota!=null&&days>quota) return json({error:`超出你的单次额度（${ROLE_LABEL[roleOf(me)]}单次≤${quota}天），请转主管以上处理`},403);
  const email=clean(b.email,120), reason=clean(b.reason,200)||"客服补天数";
  const action=b.action==="refund"?"refund":"compensate";
  const rpc=action==="refund"?"cs_refund_member":"cs_grant_member";
  const args:any=action==="refund"?{p_email:email,p_days:days,p_reason:reason,p_actor:`${ROLE_LABEL[roleOf(me)]}工号${me.agent_no}`}
    :{p_email:email,p_plan:["month","quarter","year"].includes(b.plan)?b.plan:"month",p_days:days,p_note:reason,p_actor:`${ROLE_LABEL[roleOf(me)]}工号${me.agent_no}`,p_action:"compensate"};
  const {data,error}=await db.rpc(rpc,args);
  if(error) return json({error:friendlyErr(error.message||"处理失败")},400);
  await auditLog(me,action,"user",email,{days,reason});
  const mail=action==="compensate"?await triggerMemberEmail():null;
  return json({ok:true,result:data,email:mail,
   message:action==="compensate"?"已自动补天数并写入台账，到账邮件已触发发送，用户 App 会员页实时更新":"已自动回收天数并写入退款台账，用户 App 会员页实时更新"});
 }
 if(path==="/console/grant"&&req.method==="POST"){
  if(rankOf(me)<5) return json({error:"直送会员首席起可用"},403);
  const days=Math.floor(Number(b.days)||0); if(days<1||days>99999) return json({error:"天数请填1-99999"},400);
  const email=clean(b.email,120);
  const {data,error}=await db.rpc("cs_grant_member",{p_email:email,p_plan:["month","quarter","year"].includes(b.plan)?b.plan:"month",p_days:days,p_note:clean(b.reason,200)||"客服直送会员",p_actor:`${ROLE_LABEL[roleOf(me)]}工号${me.agent_no}`,p_action:"grant"});
  if(error) return json({error:friendlyErr(error.message||"直送失败")},400);
  await auditLog(me,"grant_member","user",email,{days});
  const mail=await triggerMemberEmail();
  return json({ok:true,result:data,email:mail,message:"已直送并触发到账邮件，用户 App 会员页实时更新"});
 }
 if((path==="/console/ban"||path==="/console/unban")&&req.method==="POST"){
  if(rankOf(me)<5) return json({error:"封禁/解封首席起可用"},403);
  const email=clean(b.email,120);
  const {data,error}=await db.rpc(path==="/console/ban"?"cs_ban_user":"cs_unban_user",
    path==="/console/ban"?{p_email:email,p_reason:clean(b.reason,200),p_actor:`${ROLE_LABEL[roleOf(me)]}工号${me.agent_no}`}
    :{p_email:email,p_actor:`${ROLE_LABEL[roleOf(me)]}工号${me.agent_no}`});
  if(error) return json({error:friendlyErr(error.message||"操作失败")},400);
  await auditLog(me,path==="/console/ban"?"ban_user":"unban_user","user",email,{reason:clean(b.reason,200)});
  const mail=await triggerBanEmail();
  return json({ok:true,result:data,email:mail,
   message:path==="/console/ban"
    ?(mail.sent>0?"已封禁，封禁通知邮件已发送（真邮箱才发）":"已封禁（对方是 QQ 登录合成邮箱或邮件待发，封禁页可申诉）")
    :"已解封"});
 }
 if(path==="/console/appeals"){
  if(rankOf(me)<5) return json({error:"申诉处理首席起可用"},403);
  const {data,error}=await db.rpc("cs_list_appeals",{p_limit:100});
  if(error) return json({error:friendlyErr(error.message||"申诉加载失败")},400);
  return json({ok:true,appeals:data??[]});
 }
 if(path==="/console/appeal-review"&&req.method==="POST"){
  if(rankOf(me)<5) return json({error:"申诉处理首席起可用"},403);
  const action=b.action==="approve"?"approve":b.action==="reject"?"reject":"";
  if(!action||!clean(b.id,64)) return json({error:"参数不对"},400);
  const {data,error}=await db.rpc("cs_review_appeal",
   {p_id:clean(b.id,64),p_action:action,p_note:clean(b.note,200),
    p_actor:`${ROLE_LABEL[roleOf(me)]}工号${me.agent_no}`});
  if(error) return json({error:friendlyErr(error.message||"处理失败")},400);
  await auditLog(me,action==="approve"?"appeal_approve":"appeal_reject","user",data?.email??"",{note:clean(b.note,200)});
  const mail=await triggerBanEmail();
  return json({ok:true,result:data,email:mail,
   message:action==="approve"?"申诉已通过并解封，结果邮件已触发发送":"申诉已驳回，结果邮件已触发发送"});
 }
 if(path==="/console/agents/save"&&req.method==="POST"){
  if(rankOf(me)<6) return json({error:"创建/停用客服账号、改等级工号总监起可用"},403);
  const role=clean(b.role,30)||"agent";
  if(!ROLE_RANK[role]) return json({error:"等级不对"},400);
  if(roleOf(me)==="director"&&(ROLE_RANK[role]>4)) return json({error:"总监只能管理主管及以下"},403);
  let target:any=null;
  if(b.id){ const {data}=await db.from("support_agents").select("*").eq("id",b.id).maybeSingle(); target=data;
   if(!target) return json({error:"没找到客服"},404);
   if(roleOf(target)==="founder") return json({error:"创始人锁定：不可停用/改号/升降"},403);
   if(roleOf(me)==="director"&&rankOf(target)>4) return json({error:"总监只能管理主管及以下"},403);
   if(roleOf(target)==="director"&&(b.status==="disabled"||(b.agentNo&&clean(b.agentNo,10)!==target.agent_no)))
    return json({error:"总监锁定：不可停用/改号"},403);
  } else if(role==="founder") return json({error:"创始人已存在（1314）"},403);
  const patch:any={display_name:clean(b.displayName,40)||target?.display_name||"Aimely官方客服",role,
   status:["active","disabled"].includes(b.status)?b.status:(target?.status||"active"),
   accepting:b.accepting!==false,max_concurrent:Math.min(50,Math.max(1,Number(b.maxConcurrent)||5)),
   group_key:clean(b.groupKey,30)||target?.group_key||"default",note:clean(b.note,200),updated_at:new Date().toISOString()};
  if(b.password){ if(String(b.password).length<8) return json({error:"客服密码至少8位"},400);
   const salt=crypto.randomUUID().replace(/-/g,""); patch.password_salt=salt;
   patch.password_hash=await sha256(salt+String(b.password)); }
  let saved:any;
  if(target){ if(b.agentNo&&clean(b.agentNo,10)!==target.agent_no) patch.agent_no=clean(b.agentNo,10);
   const {data,error}=await db.from("support_agents").update(patch).eq("id",target.id).select("*").single();
   if(error) return json({error:"保存失败（工号可能重复）"},400); saved=data;
  } else { let no=clean(b.agentNo,10);
   if(!no&&(role==="agent"||role==="specialist")){
    const all=await listAgents(); let n=1001; const used=new Set(all.map((a:any)=>a.agent_no));
    while(used.has(String(n))) n++; no=String(n); }
   if(!/^[0-9]{4,6}$/.test(no)) return json({error:"高级专员起专属工号请手动填写"},400);
   const {data,error}=await db.from("support_agents").insert({agent_no:no,...patch}).select("*").single();
   if(error) return json({error:"创建失败（工号可能重复）"},400); saved=data; }
  if(b.password) await db.from("support_agent_sessions").delete().eq("agent_id",saved.id);
  await auditLog(me,target?"agent_update":"agent_create","agent",saved.agent_no,{role:roleOf(saved),status:saved.status});
  return json({ok:true,agent:agentPublic(saved)});
 }
 if(path==="/console/role-config"&&req.method==="POST"){
  if(rankOf(me)<6) return json({error:"额度配置总监起可用"},403);
  const role=clean(b.role,30); if(!ROLE_RANK[role]||role==="founder") return json({error:"等级不对"},400);
  const days=b.compensationDays===null?null:Math.max(0,Math.floor(Number(b.compensationDays)||0));
  const {error}=await db.from("support_role_config").update({compensation_days:days,updated_at:new Date().toISOString()}).eq("role_key",role);
  if(error) return json({error:"保存失败"},500);
  roleConfigAt=0; await auditLog(me,"role_quota_config","role",role,{days});
  return json({ok:true});
 }
 if(path==="/console/export"){
  if(rankOf(me)<6) return json({error:"全量数据导出总监起可用"},403);
  const [sess,tix,ags,logs]=await Promise.all([
   db.from("support_sessions").select("code,nickname,contact,human_status,agent_no,rating,created_at,closed_at").order("created_at",{ascending:false}).limit(1000),
   db.from("support_tickets").select("ticket_no,type,title,status,priority,nickname,contact_type,contact_value,created_at,resolved_at").order("created_at",{ascending:false}).limit(1000),
   db.from("support_agents").select("agent_no,display_name,role,status,presence,group_key,created_at").order("agent_no"),
   db.from("support_audit_logs").select("*").order("created_at",{ascending:false}).limit(1000)]);
  await auditLog(me,"data_export","export","",{sessions:sess.data?.length||0,tickets:tix.data?.length||0});
  return json({ok:true,exportedAt:new Date().toISOString(),sessions:sess.data||[],tickets:tix.data||[],agents:ags.data||[],auditLogs:logs.data||[]});
 }
 if(path==="/console/announcements"){
  if(rankOf(me)<6) return json({error:"渠道/公告配置总监起可用"},403);
  const {data}=await db.from("announcements").select("*").order("created_at",{ascending:false}).limit(50);
  const {data:ch}=await db.from("support_channel_config").select("*");
  return json({ok:true,announcements:data||[],channel:ch||[]});
 }
 if(path==="/console/announcement/save"&&req.method==="POST"){
  if(rankOf(me)<6) return json({error:"渠道/公告配置总监起可用"},403);
  const title=clean(b.title,120), body=clean(b.body,1000);
  if(!title||!body) return json({error:"公告标题和内容不能为空"},400);
  let q:any;
  if(b.id) q=db.from("announcements").update({title,body,pinned:!!b.pinned,active:b.active!==false}).eq("id",b.id);
  else q=db.from("announcements").insert({title,body,pinned:!!b.pinned,active:b.active!==false});
  const {error}=await q; if(error) return json({error:"公告保存失败"},500);
  await auditLog(me,"announcement_save","announcement",title,{});
  return json({ok:true});
 }
 if(path==="/console/channel/save"&&req.method==="POST"){
  if(rankOf(me)<6) return json({error:"渠道配置总监起可用"},403);
  const key=clean(b.key,60); if(!key) return json({error:"渠道key不能为空"},400);
  const {error}=await db.from("support_channel_config").upsert({key,value:b.value??{},updated_by:me.id,updated_at:new Date().toISOString()});
  if(error) return json({error:"保存失败"},500);
  await auditLog(me,"channel_config","channel",key,{});
  return json({ok:true});
 }
 if(path==="/console/audit"){
  if(roleOf(me)!=="founder") return json({error:"系统底层/日志审计仅创始人"},403);
  const {data}=await db.from("support_audit_logs").select("*").order("created_at",{ascending:false}).limit(200);
  return json({ok:true,logs:data||[]});
 }
 if(path==="/console/backup"){
  if(roleOf(me)!=="founder") return json({error:"系统备份仅创始人"},403);
  const [roles,ags,ch]=await Promise.all([
   db.from("support_role_config").select("*").order("rank"),
   db.from("support_agents").select("agent_no,display_name,role,status,presence,group_key,max_concurrent,accepting,note,created_at").order("agent_no"),
   db.from("support_channel_config").select("*")]);
  await auditLog(me,"system_backup","backup","",{});
  return json({ok:true,backupAt:new Date().toISOString(),roles:roles.data||[],agents:ags.data||[],channel:ch.data||[]});
 }
 if(path==="/console/stats"){
  const now=new Date(); const cn=new Date(now.getTime()+8*3600000);
  const start=new Date(Date.UTC(cn.getUTCFullYear(),cn.getUTCMonth(),cn.getUTCDate())-8*3600000).toISOString();
  let q=db.from("support_sessions").select("id,assigned_agent_id,rated_agent_id,rating,created_at,closed_at,human_status").gte("created_at",start);
  const {data}=await q;
  const mine=(data??[]).filter((s:any)=>s.assigned_agent_id===me.id);
  await listAgents(); const scope=rankOf(me)>=5?(data??[]):(rankOf(me)===3||rankOf(me)===4)?(data??[]).filter((x:any)=>x.assigned_agent_id===me.id||sameGroup(me,x.assigned_agent_id)):mine;
  const rated=scope.filter((s:any)=>s.rating);
  const {data:allRated}=await db.from("support_sessions").select("rating,assigned_agent_id,rated_agent_id").not("rating","is",null);
  const myRated=(allRated??[]).filter((s:any)=>(s.rated_agent_id||s.assigned_agent_id)===me.id);
  let logsQ=db.from("support_role_changes").select("*").order("created_at",{ascending:false}).limit(50);
  if(rankOf(me)<4) logsQ=logsQ.eq("agent_id",me.id);
  const {data:logs}=await logsQ;
  const agents=rankOf(me)>=3?await Promise.all((await listAgents()).filter((a:any)=>rankOf(me)>=5||a.id===me.id||sameGroup(me,a.id)).map(async(a:any)=>{
   const {data:ss}=await db.from("support_sessions").select("rating,created_at,assigned_agent_id,rated_agent_id").or(`assigned_agent_id.eq.${a.id},rated_agent_id.eq.${a.id}`);
   const today=(ss??[]).filter((s:any)=>s.created_at>=start).length;
   const rr=(ss??[]).filter((s:any)=>s.rating&&(s.rated_agent_id||s.assigned_agent_id)===a.id);
   return {...agentPublic(a),todaySessions:today,totalSessions:ss?.length||0,avgRating:rr.length?+(rr.reduce((x:number,s:any)=>x+s.rating,0)/rr.length).toFixed(2):null,ratingCount:rr.length};
  })):[];
  const myTodayRated=mine.filter((s:any)=>s.rating);
  const mySum=myRated.reduce((x:number,s:any)=>x+s.rating,0);
  const myAvg=myRated.length?mySum/myRated.length:null;
  const myRank=rankOf(me); const myRole=roleOf(me);
  const ladderRoles=ROLE_CONFIG.filter((r:any)=>r.rank<=5).sort((x:any,y:any)=>x.rank-y.rank);
  const nextCfg=myRank<5?ladderRoles.find((r:any)=>r.rank===myRank+1):null;
  const cooled=!me.last_role_change_at||Date.now()-Date.parse(me.last_role_change_at)>7*86400000;
  const cooldownDays=cooled?0:Math.ceil((Date.parse(me.last_role_change_at)+7*86400000-Date.now())/86400000);
  const needFiveStar=myAvg!=null&&myAvg<4.8?Math.ceil((4.8*myRated.length-mySum)/0.2):0;
  const promotion={role:myRole,roleLabel:ROLE_LABEL[myRole]||myRole,rank:myRank,
   nextRole:nextCfg?nextCfg.role_key:null,nextLabel:nextCfg?(ROLE_LABEL[nextCfg.role_key]||nextCfg.role_key):null,
   ratingCount:myRated.length,avgRating:myAvg!=null?+myAvg.toFixed(2):null,
   needCount:Math.max(0,10-myRated.length),avgGap:myAvg!=null?+Math.max(0,4.8-myAvg).toFixed(2):null,
   needFiveStar,cooldownDays,
   capped:myRole==="chief",manualOnly:myRole==="director",founder:myRole==="founder",
   demotionRisk:(myRole!=="founder"&&myRole!=="director"&&myRank>1&&myRated.length>=5&&myAvg!=null&&myAvg<=3.2)?"danger":
     (myRole!=="founder"&&myRole!=="director"&&myRank>1&&myRated.length>=3&&myAvg!=null&&myAvg<3.6)?"warn":"none"};
  return json({ok:true,todaySessions:scope.length,myTodaySessions:mine.length,myClosedToday:mine.filter((s:any)=>s.human_status==="closed").length,myTodayAvgRating:myTodayRated.length?+(myTodayRated.reduce((x:number,s:any)=>x+s.rating,0)/myTodayRated.length).toFixed(2):null,myTodayRatingCount:myTodayRated.length,promotion,closedToday:scope.filter((s:any)=>s.human_status==="closed").length,avgRating:rated.length?+(rated.reduce((x:number,s:any)=>x+s.rating,0)/rated.length).toFixed(2):null,ratingCount:rated.length,myAvgRating:myRated.length?+(myRated.reduce((x:number,s:any)=>x+s.rating,0)/myRated.length).toFixed(2):null,myRatingCount:myRated.length,roleChanges:(logs??[]).map((l:any)=>({agentNo:l.agent_no,fromRole:l.from_role,toRole:l.to_role,fromLabel:ROLE_LABEL[l.from_role]||l.from_role,toLabel:ROLE_LABEL[l.to_role]||l.to_role,createdAt:l.created_at})),agents});
 }
 return json({error:"not found"},404);
}

// ---------- 主入口 ----------
Deno.serve(async (req) => {
if (req.method === "OPTIONS") return new Response("ok", { headers: cors});
const path = new URL(req.url).pathname.replace(/^.*studio-support/, "") || "/";

await ensureRoles();
if (path === "/health") return json({ ok: true, feishuConfigured, smtpConfigured: !!(Deno.env.get("SMTP_USER") && (Deno.env.get("SMTP_PASS") || Deno.env.get("SMTP_PASSWORD")))});
if (path === "/feishu/event" && req.method === "POST") return handleFeishuEvent(req);
if (path.startsWith("/console/")) return handleConsole(req, path);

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
let sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效，请刷新重试"}, 401);
sess = await checkHumanTimeout(sess);
const content = maskSensitive(clean(b.content, 1000)).text;
if (!content) return json({ error: "消息不能为空"}, 400);
if (sess.human_status === "closed") return json({ error: "本次人工对话已结束，消息未发送。请重新转人工或提交工单。", closed: true}, 409); // 已结束拦截: 不入库不推送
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
if (sess.human_status === "human" && inServiceHours()) await pushToFeishu(sess, content, msg.id); // 非时段留言只保存不推送飞书
const autoT = await autoTicketFromMessage(sess, content).catch(() => null);
return json({ ok: true, id: msg.id, feishuConfigured, ticketNo: autoT?.ticket_no || null});
}

if (path === "/messages" && req.method === "GET") {
const u = new URL(req.url);
let sess = await getSession(clean(u.searchParams.get("sessionCode"), 20), clean(u.searchParams.get("visitorSecret"), 100));
if (!sess) return json({ error: "会话无效"}, 401);
sess = await checkHumanTimeout(sess);
const after = Math.max(0, parseInt(u.searchParams.get("after") || "0") || 0);
const { data} = await (await getDb()).from("support_messages")
.select("id,sender,content,created_at,agent_id,agent_no,agent_role")
.eq("session_id", sess.id).gt("id", after).order("id").limit(100);
const curAgent = await sessionAgent(sess);
const agentMap = new Map((await listAgents()).map((a: any) => [a.id, a]));
const msgs = (data ?? []).map((m: any) => {
  const a = m.agent_id ? agentMap.get(m.agent_id) : null;
  return { ...m, agentNo: m.agent_no || a?.agent_no || null,
    agentRole: m.agent_role || (a ? roleOf(a) : null),
    agentAvatar: a ? avatarOf(a) : null, agentAvatarVersion: a?.avatar_version || 0 };
});
// 历史消息头像同步: 本会话出现过的客服当前头像, 换头像后旧消息一起更新
const agentAvatars: Record<string,any> = {};
const { data: histAgents } = await (await getDb()).from("support_messages")
  .select("agent_id").eq("session_id", sess.id).not("agent_id", "is", null).limit(500);
const histIds = new Set((histAgents ?? []).map((x: any) => x.agent_id));
if (sess.assigned_agent_id) histIds.add(sess.assigned_agent_id);
for (const a of agentMap.values()) if (histIds.has(a.id)) agentAvatars[a.agent_no] =
  { avatar: avatarOf(a), version: a.avatar_version || 0, role: roleOf(a) };
return json({ ok: true, messages: msgs, feishuConfigured,
humanStatus: sess.human_status || "bot", agentNo: sess.agent_no || null,
agentName: curAgent?.display_name || null, agentRole: curAgent ? roleOf(curAgent) : null,
agentAvatar: curAgent ? avatarOf(curAgent) : null, agentAvatarVersion: curAgent?.avatar_version || 0, agentAvatars,
rating: sess.rating ?? null, closedBy: sess.closed_by || null, serviceHours: inServiceHours(), queuePosition: await queueInfo(sess), duration: sess.human_status === "human" ? durationText(sess) : null});
}

if (path === "/human/start" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
let sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效，请刷新重试"}, 401);
if (!inServiceHours()) {
sess = await checkHumanTimeout(sess);
await (await getDb()).from("support_messages").insert({ session_id: sess.id, sender: "system", content: SERVICE_HOURS_MSG });
return json({ ok: true, agentNo: null, humanStatus: "bot", feishuConfigured, offline: true, serviceHours: false, message: SERVICE_HOURS_MSG });
}
if (sess.human_status === "human" && sess.agent_no) {
const cur = await sessionAgent(sess);
return json({ ok: true, agentNo: sess.agent_no, agentName: cur?.display_name || null, agentRole: cur ? roleOf(cur) : null, agentAvatar: cur ? avatarOf(cur) : null, agentAvatarVersion: cur?.avatar_version || 0, humanStatus: "human", feishuConfigured});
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
  content: transferCopy(agent) },
{ session_id: sess.id, sender: "agent", ...snapOf(agent),
  content: welcomeOf(agent) },
]);
} else {
const online = await anyOnlineAgent();
const pos = await queueInfo({ ...sess, human_status: "human", assigned_agent_id: null });
await db.from("support_messages").insert({
session_id: sess.id, sender: "system",
content: online
? `客服正忙，您已进入排队${pos && pos > 1 ? "，前面还有 " + (pos - 1) + " 位" : ""}，您可以先把问题发在这里，客服接入后会看到。`
: inServiceHours() ? "当前客服不在线，您可以先留言把问题发在这里，留言会保存，客服上线后会第一时间回复您；紧急问题也可以提交工单。" : SERVICE_HOURS_MSG,
});
}
if (feishuConfigured) {
await feishuNotify(`${atAgent(agent)} 【Aimely客服】有用户转人工啦（会话 ${sess.code}${agent ? "，已分配工号 "+agent.agent_no : "，待认领"}），请引用回复这条消息接待，结束时引用回复「结束对话」。`, sess.id);
}
return json({ ok: true, agentNo: agent?.agent_no || null, agentName: agent?.display_name || null, agentRole: agent ? roleOf(agent) : null, agentAvatar: agent ? avatarOf(agent) : null, agentAvatarVersion: agent?.avatar_version || 0, humanStatus: "human", feishuConfigured, queuePosition: agent ? null : await queueInfo({ ...sess, human_status: "human", assigned_agent_id: null }), offline: !agent && !(await anyOnlineAgent()), serviceHours: inServiceHours()});
}

if (path === "/human/end" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效"}, 401);
await closeHuman(sess, "visitor");
if (feishuConfigured) {
await feishuSend(`<at user_id="all">所有人</at> 会话 ${sess.code} 已由用户结束人工对话（接待时长 ${durationText(sess) || "-"}），用户端正在邀请评分。`).catch(() => {});
}
return json({ ok: true, humanStatus: "closed", agentNo: sess.agent_no || null});
}

if (path === "/rating" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效"}, 401);
if (sess.human_status !== "closed") return json({ error: "对话结束后才能评分"}, 409);
if (sess.closed_by === "service_hours") return json({ ok: true, skipped: true, serviceHours: false }); // 非时段自动结束不评分
if (sess.rating) return json({ ok: true, alreadyRated: true, rating: sess.rating});
if (b.skip === true) { // 跳过评价: 机器人推飞书未评价, 只推一次
if (sess.rating_comment === "__skipped__") return json({ ok: true, skipped: true, already: true});
await (await getDb()).from("support_sessions").update({
rating_comment: "__skipped__", rated_at: new Date().toISOString(),
}).eq("id", sess.id);
if (feishuConfigured) {
const agent = await sessionAgent(sess);
await feishuSend(`${atAgent(agent)} 【Aimely客服评分】会话 ${sess.code}（工号 ${sess.agent_no || "-"}）用户跳过评价，未评价。`).catch(() => {});
}
return json({ ok: true, skipped: true});
}
const score = Math.round(Number(b.score) || 0);
if (score < 1 || score > 5) return json({ error: "评分需为 1-5 星"}, 400);
const comment = clean(b.comment, 300);
await (await getDb()).from("support_sessions").update({
rating: score, rating_comment: comment, rated_at: new Date().toISOString(),
rated_agent_id: sess.rated_agent_id || sess.assigned_agent_id || null,
rated_agent_no: sess.rated_agent_no || sess.agent_no || null,
}).eq("id", sess.id);
// 好评自动升降: >=10评均分>=4.8升一级(首席封顶), >=5评均分<=3.2降一级(见习保底),
// 7天冷却; 创始人1314最高不可升降
try {
const rated = await sessionAgent(sess);
if (rated && !["founder","director"].includes(roleOf(rated))) {
const db4 = await getDb();
const { data: rs0 } = await db4.from("support_sessions").select("rating,assigned_agent_id,rated_agent_id")
.not("rating", "is", null);
const rs=(rs0??[]).filter((x:any)=>(x.rated_agent_id||x.assigned_agent_id)===rated.id);
const cnt = rs?.length ?? 0;
const avg = cnt ? rs.reduce((a: number, x: any) => a + x.rating, 0) / cnt : 0;
const cooled = !rated.last_role_change_at ||
Date.now() - Date.parse(rated.last_role_change_at) > 7 * 86400000;
const ladder = ROLE_CONFIG.filter((r:any)=>r.rank<=5).sort((x:any,y:any)=>x.rank-y.rank).map((r:any)=>r.role_key); // 自动升封顶首席, 总监手动任命
const idx = ladder.indexOf(roleOf(rated));
let next: string | null = null;
if (cooled && cnt >= 10 && avg >= 4.8 && idx >= 0 && idx < ladder.length - 1) next = ladder[idx + 1];
else if (cooled && cnt >= 5 && avg <= 3.2 && idx > 0) next = ladder[idx - 1];
if (next) {
await db4.from("support_agents").update({ role: next,
last_role_change_at: new Date().toISOString(), updated_at: new Date().toISOString() }).eq("id", rated.id);
if (feishuConfigured) await feishuSend(`${atAgent(rated)} 【客服等级${ROLE_RANK[next] > ROLE_RANK[roleOf(rated)] ? "晋升" : "调整"}】工号 ${rated.agent_no} 累计 ${cnt} 评均分 ${avg.toFixed(2)}，等级由${ROLE_LABEL[roleOf(rated)]}调整为${ROLE_LABEL[next]}。`).catch(() => {});
}
}
} catch (_) {}
if (score <= 2) { // 低分自动建投诉工单跟进
const t = await createTicket({ type: "complaint", priority: "high", source: "auto",
title: `低分评价跟进（${score}星）`, description: comment || "用户未填写文字评价",
sessionId: sess.id, assignedAgentId: sess.assigned_agent_id || null,
nickname: sess.nickname, contact: sess.contact}).catch(() => null);
if (t) await notifyTicket(t, await sessionAgent(sess));
}
if (feishuConfigured) {
const stars = "★".repeat(score) + "☆".repeat(5 - score);
await feishuSend(`<at user_id="all">所有人</at> 【Aimely客服评分】会话 ${sess.code}（工号 ${sess.agent_no || "-"}）用户评分 ${stars} ${score} 星` +
(comment ? `\n评价：${comment}` : "\n用户未填写文字评价。")).catch(() => {});
}
return json({ ok: true, rating: score});
}

if (path === "/ticket" && req.method === "POST") {
const b = await req.json().catch(() => ({}));
const sess = await getSession(clean(b.sessionCode, 20), clean(b.visitorSecret, 100));
if (!sess) return json({ error: "会话无效，请刷新重试"}, 401);
const title = clean(b.title, 120);
if (!title) return json({ error: "请填写工单标题"}, 400);
const agent = await sessionAgent(sess);
const t = await createTicket({ type: b.type, title,
description: clean(b.description, 1000), source: "user",
priority: ticketTypeOf(b.type) === "complaint" || ticketTypeOf(b.type) === "refund" ? "high" : "normal",
sessionId: sess.id, assignedAgentId: sess.assigned_agent_id || null,
nickname: sess.nickname, contact: clean(b.contact, 60) || sess.contact,
contactType: clean(b.contactType, 20), contactValue: clean(b.contactValue, 80)});
if (!t) return json({ error: "工单创建失败，请稍后再试"}, 500);
const ticketRemind = "工单收到啦，已提交给客服，24小时内处理，处理结果会通过您留的联系方式通知您，请您注意查收处理回复喔。";
const { error: botErr } = await (await getDb()).from("support_messages").insert({ session_id: sess.id, sender: "bot", content: ticketRemind});
if (botErr) await (await getDb()).from("support_messages").insert({ session_id: sess.id, sender: "system", content: ticketRemind});
await notifyTicket(t, agent);
return json({ ok: true, ticketNo: t.ticket_no, type: t.type, status: t.status});
}

if (path === "/tickets" && req.method === "GET") {
const u = new URL(req.url);
let sess = await getSession(clean(u.searchParams.get("sessionCode"), 20), clean(u.searchParams.get("visitorSecret"), 100));
if (!sess) return json({ error: "会话无效"}, 401);
sess = await checkHumanTimeout(sess);
const nos = clean(u.searchParams.get("nos"), 500).split(",")
.map((x) => x.trim()).filter((x) => /^T-[0-9]{8}-[A-Z0-9]{4}$/.test(x)).slice(0, 20);
const dbT = await getDb();
const bySession = (await dbT.from("support_tickets")
.select("ticket_no,type,title,status,resolution,created_at,updated_at")
.eq("session_id", sess.id).order("created_at", { ascending: false}).limit(20)).data ?? [];
let byNos: any[] = [];
if (nos.length) byNos = (await dbT.from("support_tickets")
.select("ticket_no,type,title,status,resolution,created_at,updated_at")
.in("ticket_no", nos).order("created_at", { ascending: false}).limit(20)).data ?? [];
const seen = new Set<string>(); const tickets: any[] = [];
for (const t of [...bySession, ...byNos]) if (!seen.has(t.ticket_no)) { seen.add(t.ticket_no); tickets.push(t); }
return json({ ok: true, tickets });
}

if (path === "/tickets/escalate-check" && req.method === "POST") {
const n = await escalateOverdueTickets();
return json({ ok: true, escalated: n});
}

if (path === "/admin/ticket-email" && req.method === "POST") {
const admin = await requireAdmin(req);
if (!admin) return json({ error: "需要管理员登录"}, 401);
const b = await req.json().catch(() => ({}));
const to = clean(b.to, 80), subject = clean(b.subject, 120), text = clean(b.text, 3000);
if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(to) || !subject || !text)
return json({ error: "收件邮箱/主题/正文不完整"}, 400);
const smtpUser = Deno.env.get("SMTP_USER") || "";
const smtpPass = Deno.env.get("SMTP_PASS") || Deno.env.get("SMTP_PASSWORD") || "";
if (!smtpUser || !smtpPass) return json({ error: "邮件服务未配置"}, 500);
try {
await Promise.race([sendMail({ host: Deno.env.get("SMTP_HOST") || "smtp.qq.com",
port: Number(Deno.env.get("SMTP_PORT") || "465"), user: smtpUser, pass: smtpPass,
from: Deno.env.get("SMTP_FROM") || smtpUser, fromName: "Aimely客服",
to, subject, text,
html: `<div style="font-family:sans-serif;line-height:1.8">${text.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/\n/g,"<br>")}<p>—— Aimely 小方块团队</p></div>`}),
new Promise((_, rej) => setTimeout(() => rej(new Error("smtp timeout 25s")), 25000))]);
} catch (e) {
return json({ error: "邮件发送失败：" + (e instanceof Error ? e.message : String(e)) }, 502);
}
const no = clean(b.ticketNo, 30);
if (no) {
const db = await getDb();
const { data: t } = await db.from("support_tickets").select("*").eq("ticket_no", no).maybeSingle();
if (t) {
await db.from("support_tickets").update({ status: t.status === "open" ? "processing" : t.status,
first_response_at: t.first_response_at || new Date().toISOString(),
resolution: (t.resolution ? t.resolution + "\n" : "") + `已邮件回复 ${to}：${subject}`,
updated_at: new Date().toISOString()}).eq("id", t.id);
await auditLog(senderAgent,"ticket_update","ticket",no,{status:newStatus,via:"feishu"});
if (t.session_id) await db.from("support_messages").insert({ session_id: t.session_id, sender: "system",
content: `工单 ${no} 已通过邮件回复到 ${to}，请留意邮箱。`});
}
}
return json({ ok: true, sent: true});
}


// 一键邮件提醒更新(仅管理员): 分批发送, 同用户同版本成功只发一次,
// 失败记台账可重试(本轮失败名单由后台传 exclude, 避免同轮死循环)。
// dryRun=true 只返回待发人数与模板预览, 不真发。
if (path === "/admin/update-reminder" && req.method === "POST") {
const admin = await requireAdmin(req);
if (!admin) return json({ error: "需要管理员登录"}, 401);
const b = await req.json().catch(() => ({}));
const dryRun = b.dryRun === true;
const exclude = Array.isArray(b.exclude) ? b.exclude.filter((x: any) => /^[0-9a-f-]{36}$/i.test(String(x))).slice(0, 500) : [];
const db = await getDb();
const { data: info, error: tErr } = await db.rpc("admin_update_reminder_targets",
{ p_limit: dryRun ? 1 : 10, p_exclude: exclude});
if (tErr) return json({ error: "查询未更新用户失败：" + tErr.message }, 500);
const home = "https://sunweidong772-blip.github.io/couple-space-clay/";
const subject = `Aimely 有新版本 v${info.latestVersion} 啦，记得更新哦`;
const makeText = (t: any) =>
`嗨${t?.nickname ? " " + t.nickname : ""}，Aimely 已经更新到 v${info.latestVersion}，你现在用的是 v${t?.app_version || "旧版本"}，建议尽快更新到最新版，两个人都要更新哦。\n\n这次更新了什么：\n${info.changelog || "修复与体验优化"}\n\n下载最新版（直达 APK）：\n${info.downloadUrl}\n\n也可以打开 Aimely 主页下载：\n${home}\n\n打开 App 也会自动提示更新。安装时提示「未验证/有风险」点继续安装即可，只从上面链接和官方群下载。\n\n—— Aimely 小方块团队`;
if (dryRun) return json({ ok: true, dryRun: true, remaining: info.remaining,
latestVersion: info.latestVersion, subject, preview: makeText(info.targets?.[0] || { nickname: "示例", app_version: "1.5.38" })});
const smtpUser = Deno.env.get("SMTP_USER") || "";
const smtpPass = Deno.env.get("SMTP_PASS") || Deno.env.get("SMTP_PASSWORD") || "";
if (!smtpUser || !smtpPass) return json({ error: "邮件服务未配置"}, 500);
const batch = /^[0-9a-f-]{36}$/i.test(String(b.batch || "")) ? String(b.batch) : crypto.randomUUID();
let sent = 0, failed = 0; const failedIds: string[] = [];
for (const t of (info.targets ?? [])) {
const text = makeText(t);
try {
await Promise.race([sendMail({ host: Deno.env.get("SMTP_HOST") || "smtp.qq.com",
port: Number(Deno.env.get("SMTP_PORT") || "465"), user: smtpUser, pass: smtpPass,
from: Deno.env.get("SMTP_FROM") || smtpUser, fromName: "Aimely",
to: t.email, subject, text,
html: `<div style="font-family:sans-serif;line-height:1.8">${text.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/\n/g,"<br>")}</div>`}),
new Promise((_, rej) => setTimeout(() => rej(new Error("smtp timeout 25s")), 25000))]);
await db.rpc("admin_log_update_reminder", { p_batch: batch, p_user_id: t.user_id,
p_email: t.email, p_version: info.latestVersion, p_build: info.latestBuild,
p_status: "sent", p_error: null});
sent++;
} catch (e) {
failed++; failedIds.push(t.user_id);
await db.rpc("admin_log_update_reminder", { p_batch: batch, p_user_id: t.user_id,
p_email: t.email, p_version: info.latestVersion, p_build: info.latestBuild,
p_status: "failed", p_error: e instanceof Error ? e.message : String(e)}).catch(() => {});
}
}
return json({ ok: true, batch, sent, failed, failedIds,
remaining: Math.max(0, (info.remaining ?? 0) - sent - failed),
latestVersion: info.latestVersion });
}

return json({ error: "not found"}, 404);
});
