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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const path = new URL(req.url).pathname;
  if (path.endsWith("/health")) return json({ ok: true, configured });
  if (!configured) return json({ ok: false, configured: false, msg: "客服开放API还没配置好" }, 503);
  try {
    const { query, userid } = await req.json();
    if (!query || String(query).length > 500) return json({ ok: false, msg: "问题为空或太长" }, 400);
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
    if (!data || data.code !== 0) return json({ ok: false, msg: "小客服暂时没回上，请稍后再试" }, 502);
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
    const needHuman = /转接人工|转发给客服|转人工/.test(answer);
    return json({ ok: true, answer, status: data.data?.status ?? "", options, needHuman });
  } catch {
    return json({ ok: false, msg: "小客服暂时没回上，请稍后再试" }, 502);
  }
});
