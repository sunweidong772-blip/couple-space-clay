// Aimely 原生客服代理：App -> 本函数 -> 微信对话开放平台开放 API
// 凭证只存服务端 Secret：WX_CS_APPID / WX_CS_TOKEN / WX_CS_AESKEY
// 接口：POST /query {query, userid} ; GET /health
// 官方文档：/v2/token 换 access_token(2h)，/v2/bot/query 加密 body
import md5 from "npm:md5@2.3.0";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...cors, "Content-Type": "application/json" } });

const APPID = Deno.env.get("WX_CS_APPID") ?? "";
const TOKEN = Deno.env.get("WX_CS_TOKEN") ?? "";
const AESKEY = Deno.env.get("WX_CS_AESKEY") ?? "";
const configured = !!(APPID && TOKEN && AESKEY);

let cachedToken = "";
let cachedUntil = 0;

function headers(body: string, extra: Record<string, string>) {
  const ts = String(Math.floor(Date.now() / 1000));
  const nonce = crypto.randomUUID().replace(/-/g, "").slice(0, 24);
  const sign = md5(TOKEN + ts + nonce + md5(body));
  return {
    "Content-Type": "application/json",
    request_id: crypto.randomUUID(),
    timestamp: ts,
    nonce,
    sign,
    ...extra,
  };
}

async function aesKey(): Promise<CryptoKey> {
  const raw = Uint8Array.from(atob(AESKEY + "="), (c) => c.charCodeAt(0));
  return await crypto.subtle.importKey("raw", raw, { name: "AES-CBC" }, false, ["encrypt", "decrypt"]);
}
async function encrypt(text: string): Promise<string> {
  const raw = Uint8Array.from(atob(AESKEY + "="), (c) => c.charCodeAt(0));
  const iv = raw.slice(0, 16);
  const buf = await crypto.subtle.encrypt({ name: "AES-CBC", iv }, await aesKey(), new TextEncoder().encode(text));
  return btoa(String.fromCharCode(...new Uint8Array(buf)));
}
async function decrypt(b64: string): Promise<string> {
  const raw = Uint8Array.from(atob(AESKEY + "="), (c) => c.charCodeAt(0));
  const iv = raw.slice(0, 16);
  const data = Uint8Array.from(atob(b64.trim()), (c) => c.charCodeAt(0));
  const buf = await crypto.subtle.decrypt({ name: "AES-CBC", iv }, await aesKey(), data);
  return new TextDecoder().decode(buf);
}

async function accessToken(): Promise<string> {
  if (cachedToken && Date.now() < cachedUntil) return cachedToken;
  const body = JSON.stringify({});
  const r = await fetch("https://openaiapi.weixin.qq.com/v2/token", {
    method: "POST",
    headers: headers(body, { "X-APPID": APPID }),
    body,
  });
  const d = await r.json().catch(() => null);
  const t = d?.data?.access_token;
  if (!t) throw new Error("token_exchange_failed");
  cachedToken = t;
  cachedUntil = Date.now() + 100 * 60 * 1000;
  return t;
}


// 本地精选问答: 简单高频问题直接答准, 不依赖对话平台知识库命中质量;
// 平台答不上/答非所问时也用这里兜底。口径与 App 现行政策一致。
const LOCAL_FAQ: [RegExp, string][] = [
  [/会员.*(怎么|如何|开通|购买|买)|怎么开通|开通会员/, "开通会员在 App「我的」→ Aimely Plus，选初心月 12 元、心动季 30 元或四季 98 元，用微信或支付宝付款就可以啦。一人开通、两个人一起生效。付款后没到账先别重复付，点转人工或提交工单找真人核对补天数。"],
  [/多少钱|价格|收费|免费/, "基础功能免费哦。会员初心月 12 元/30天、心动季 30 元/90天、四季 98 元/365天，一人开通两个人一起用。"],
  [/绑定|配对码/, "绑定很简单：一人在「双人绑定」页生成 6 位配对码，另一人输入这个码就绑好啦。配对码 24 小时内有效，过期重新生成就行。"],
  [/退款|退钱/, "退款政策：没到账或重复支付不退钱、直接补对应天数；想退款按剩余天数比例退。点右上角「提交工单」选退款，或转人工，把订单情况发给真人核对处理。"],
  [/主题|换色|贴纸|相框/, "在「我的」→「专属贴纸与主题」里选，奶油粉免费，其余主题和相册贴纸相框是 Aimely Plus 专属。选好后全 App 界面会一起换色哦。"],
  [/工单|投诉/, "点右上角「提交工单」，选投诉/退款/故障等类型填好提交就行，客服处理后会在这里通知你。也可以直接把问题发给我，我帮你转人工。"],
  [/消息.*(没|不).*互通|收不到消息|消息.*吞/, "先确认两个人都是最新版、已绑定、都开着 App。再不行把两个人版本号发给真人，点转人工就能查同步通道。"],
  [/定位|轨迹|位置/, "定位轨迹在首页「定位轨迹」，需要两个人都在授权中心同意定位共享并给 App 定位权限。普通用户看今天轨迹，会员可回放近 7 天。"],
  [/权限/, "在「我的」→ 授权中心开定位共享/自动报备，两个人都要同意才生效。系统弹窗时记得允许定位和运动权限哦。"],
  [/积分|打卡|签到|补签/, "每天双人打卡得积分：签到 +5、双方齐签额外 +10，会员双倍。积分兑换：30 分换抽奖次数、50 分换补签卡、520 分换会员 30 天，直接抽 50 分一次。在活动中心就能打卡兑换。"],
  [/兑换码/, "在 Aimely Plus 页下方输入兑换码点兑换，两个人一起生效。兑换码没用过可退，已用按剩余天数处理。"],
  [/下载|更新|升级|最新版/, "打开 App 会自动检查更新，也可以去产品主页下载最新版。旧版能直接升到最新版，不用一版一版升。"],
  [/封禁|封号|申诉/, "账号被封会在 App 显示封禁页，可以在封禁页提交申诉，后台审核后解封。也可以提交工单选账号类型说明情况。"],
  [/相册|照片/, "情侣相册在首页入口，上传照片两个人都能看到，还能给每张照片写一句话。会员可选专属贴纸相框。"],
  [/看片|一起看/, "一起看片在首页入口，两个人选同一部片就能同步播放、暂停和拖进度，还能发弹幕聊天。"],
  [/你好|hi|hello|在吗/i, "嗨，我是 Aimely 客服小me。绑定、会员、定位、消息、退款，哪里卡住都可以问我；想找真人点右上角转人工哦。"],
];
function localAnswer(q: string): string | null {
  for (const [re, a] of LOCAL_FAQ) if (re.test(q)) return a;
  return null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const path = new URL(req.url).pathname;
  if (path.endsWith("/health")) return json({ ok: true, configured });
  if (!configured) return json({ ok: false, configured: false, msg: "客服开放API还没配置好" }, 503);
  try {
    const { query, userid } = await req.json();
    if (!query || String(query).length > 500) return json({ ok: false, msg: "问题为空或太长" }, 400);
    const local = localAnswer(String(query));
    if (local) return json({ ok: true, answer: local, status: "LOCAL_FAQ", options: [], needHuman: false });
    const plain = JSON.stringify({
      query: String(query),
      env: "online",
      first_priority_skills: [],
      second_priority_skills: [],
      user_name: "Aimely用户",
      avatar: "",
      userid: String(userid || "aimely-guest").slice(0, 64),
    });
    const body = await encrypt(plain);
    const token = await accessToken();
    const r = await fetch("https://openaiapi.weixin.qq.com/v2/bot/query", {
      method: "POST",
      headers: { ...headers(body, { "X-OPENAI-TOKEN": token }), "Content-Type": "text/plain" },
      body,
    });
    const text = await r.text();
    let data: any = null;
    try { data = JSON.parse(await decrypt(text)); } catch { try { data = JSON.parse(text); } catch { /* ignore */ } }
    if (!data || data.code !== 0) {
      const fb = localAnswer(String(query));
      if (fb) return json({ ok: true, answer: fb, status: "LOCAL_FAQ", options: [], needHuman: false });
      return json({ ok: true, answer: "这个问题小me还没学好，你可以换个说法，或者点右上角转人工、提交工单找真人哦。", status: "FALLBACK", options: ["转人工", "提交工单"], needHuman: false });
    }
    let answer = String(data.data?.answer ?? "");
    // 富文本 JSON 只取可读字段，纯文本去 HTML 标签
    try {
      const obj = JSON.parse(answer);
      answer = obj?.news?.articles?.[0]?.title || obj?.name || "小客服给你发了个内容，回复转人工可以看详情哦";
    } catch {
      answer = answer.replace(/<[^>]+>/g, "");
    }
    const options = (data.data?.options ?? []).map((o: any) => o.title).filter(Boolean).slice(0, 4);
    // 开放API(channel 2)会话不进客服面板:命中转人工话术时标记 needHuman,
    // App 据此切到 H5 承载页(channel 7)由用户发送「转人工」进面板待接入。
    // 只有答案本身是转人工话术才切人工, 答案里顺带提一句"转人工"不误切
    const needHuman = /^(正在|马上|这就)?(为你|为您)?(转接|转到)人工/.test(answer.trim());
    if (!answer.trim() || /没听懂|不明白|无法回答|换个说法/.test(answer)) {
      const fb = localAnswer(String(query));
      return json({ ok: true, answer: fb || "这个问题小me还没学好，你可以换个说法，或者点右上角转人工、提交工单找真人哦。", status: "FALLBACK", options: ["转人工"], needHuman: false });
    }
    return json({ ok: true, answer, status: data.data?.status ?? "", options, needHuman });
  } catch {
    return json({ ok: false, msg: "小客服暂时没回上，请稍后再试" }, 502);
  }
});
