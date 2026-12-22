// Aimely 微信 + 支付宝支付服务端 — Supabase Edge Function（免费额度）
// 为什么不用 Cloudflare Worker 的 workers.dev 域名：该域名在国内被 DNS 污染、
// 手机连不上（2026-12-17 真机实测「支付服务没连上」，GreatFire 亦显示持续封锁），
// 微信/支付宝的回调服务器同样连不进来。supabase.co 域名已在小程序 request
// 合法域名里、且真机情侣码校验已实测可达，故支付接口平移到这里。
// 部署：.github/workflows/deploy-pay-function.yml（--no-verify-jwt，回调无 JWT）；
// 密钥在 Supabase Edge Function Secrets，SUPABASE_URL/SERVICE_ROLE_KEY 平台自动注入。
// 路由：
//   GET  /health          健康检查（不回任何密钥信息）
//   POST /pay/create      {loginCode, plan, coupleCode} → JSAPI 下单参数
//   POST /pay/query       {orderNo} → 查单（回调没到时主动向微信查并补开通）
//   POST /pay/notify      旧JSAPI回调(保留兼容,小程序已改虚拟支付)
//   POST /vpay/create     虚拟支付道具直购下单 -> wx.requestVirtualPayment参数
//   POST /vpay/query      虚拟支付查单补开通
//   POST /vpay/notify     虚拟支付发货推送 xpay_goods_deliver_notify
//   POST /alipay/create   {plan, coupleCode} → 支付宝 APP 支付签名订单串
//   POST /alipay/query    {orderNo} → 查单并在已支付时补开通
//   POST /alipay/notify   支付宝异步回调（RSA2 验签后开通）
// 订单与会员存 Supabase（pay_orders 表 + couple_members，见 ../supabase/pay_orders.sql），
// 开通后 App 每分钟 syncServerAssets 自动同步会员，不需要 MQTT。
//
// 非密钥变量（wrangler.toml [vars]）：WX_PAY_APP_ID、SUPABASE_URL
// 密钥（wrangler secret put / 控制台 Variables and Secrets，勿写进代码）：
//   WX_APP_SECRET            小程序 AppSecret（MP 后台 开发设置 里取，换 openid 用）
//   WX_PAY_MCH_ID            商户号
//   WX_PAY_API_V3_KEY        APIv3 密钥（32 位）
//   WX_PAY_CERT_SERIAL       商户证书序列号
//   WX_PAY_PRIVATE_KEY       商户私钥 PEM（apiclient_key.pem 全文，换行可写 \n）
//   SUPABASE_SERVICE_ROLE_KEY Supabase service_role key（只放 Worker，绝不进小程序/App）
// 可选：WX_PAY_NOTIFY_URL（不填则用请求域名拼 /pay/notify）
// 支付宝密钥（同样只放 Worker Secret）：
//   ALIPAY_APP_ID / ALIPAY_PRIVATE_KEY（应用私钥）/ ALIPAY_PUBLIC_KEY（支付宝公钥）

const PLANS = { // 权威价格（分），前端改价无效；套餐名与 App Aimely Plus 一致
  month:   { name: 'Aimely Plus 初心月', priceFen: 1200, days: 30 },
  quarter: { name: 'Aimely Plus 心动季', priceFen: 3000, days: 90 },
  year:    { name: 'Aimely Plus 四季',   priceFen: 9800, days: 365 },
  trial:   { name: 'Aimely Plus 体验1天', priceFen: 1, days: 1 },
};
// 内部套餐 -> MP虚拟支付道具ID(2026-12-22后台已建,未发布);env可覆盖
const VPAY_PRODUCT = { month: 'plus_month', quarter: 'plus_season', year: 'plus_year', trial: 'plus_trial_1d' };
const WX_API = 'https://api.mch.weixin.qq.com';

const json = (obj, status = 200) => new Response(JSON.stringify(obj), {
  status, headers: { 'Content-Type': 'application/json; charset=utf-8' },
});
const fail = (msg, status = 200) => json({ ok: false, msg }, status);
const nonce = () => [...crypto.getRandomValues(new Uint8Array(16))]
  .map(b => b.toString(16).padStart(2, '0')).join('');
const fmtDate = iso => (iso ? String(iso).slice(0, 10) : '');

function configured(env) {
  return !!(env.WX_PAY_APP_ID && env.WX_APP_SECRET && env.WX_PAY_MCH_ID &&
    env.WX_PAY_API_V3_KEY && env.WX_PAY_CERT_SERIAL && env.WX_PAY_PRIVATE_KEY &&
    env.SUPABASE_URL && env.SUPABASE_SERVICE_ROLE_KEY);
}

// ---- 商户私钥签名（RSA-SHA256，WebCrypto）----
const _keyCache = new Map();
function pemDer(pem) {
  const b64 = String(pem).replace(/\\n/g, '\n')
    .replace(/-----BEGIN [^-]+-----/, '').replace(/-----END [^-]+-----/, '')
    .replace(/\s/g, '');
  return Uint8Array.from(atob(b64), c => c.charCodeAt(0));
}
async function importRsaKey(pem, usage) {
  const cacheKey = usage + ':' + String(pem).slice(0, 64) + ':' + String(pem).length;
  if (_keyCache.has(cacheKey)) return _keyCache.get(cacheKey);
  const key = await crypto.subtle.importKey(
    usage === 'sign' ? 'pkcs8' : 'spki', pemDer(pem).buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, [usage]);
  _keyCache.set(cacheKey, key);
  return key;
}
async function rsaSignWith(pem, message) {
  const key = await importRsaKey(pem, 'sign');
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key,
    new TextEncoder().encode(message));
  return btoa(String.fromCharCode(...new Uint8Array(sig)));
}
async function rsaSign(env, message) {
  return rsaSignWith(env.WX_PAY_PRIVATE_KEY, message);
}
async function wxRequest(env, method, path, bodyObj) {
  const body = bodyObj ? JSON.stringify(bodyObj) : '';
  const ts = Math.floor(Date.now() / 1000).toString(), n = nonce();
  const sig = await rsaSign(env, [method, path, ts, n, body].join('\n') + '\n');
  const res = await fetch(WX_API + path, {
    method,
    headers: {
      Authorization: `WECHATPAY2-SHA256-RSA2048 mchid="${env.WX_PAY_MCH_ID}",nonce_str="${n}",signature="${sig}",timestamp="${ts}",serial_no="${env.WX_PAY_CERT_SERIAL}"`,
      'Content-Type': 'application/json', Accept: 'application/json',
    },
    body: body || undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.message || ('微信支付HTTP ' + res.status));
  return data;
}

// ---- Supabase（service_role，只在 Worker 里用）----
async function sb(env, path, opts = {}) {
  const res = await fetch(env.SUPABASE_URL + path, {
    ...opts,
    headers: {
      apikey: env.SUPABASE_SERVICE_ROLE_KEY,
      Authorization: 'Bearer ' + env.SUPABASE_SERVICE_ROLE_KEY,
      'Content-Type': 'application/json',
      ...(opts.headers || {}),
    },
  });
  const data = await res.json().catch(() => null);
  if (!res.ok) throw new Error('数据库请求失败 HTTP ' + res.status +
    (data && data.code ? ' (' + data.code + ')' : ''));
  return data;
}
const sbRpc = (env, fn, args) =>
  sb(env, '/rest/v1/rpc/' + fn, { method: 'POST', body: JSON.stringify(args) });

async function checkCoupleCode(env, code) {
  try {
    const r = await sbRpc(env, 'check_couple_code', { p_code: code });
    return !!(r && r.ok === true);
  } catch (_) { return false; } // 校验异常拒绝下单，宁可不收
}

// 幂等开通：SQL 里行锁 + 只开通一次（见 supabase/pay_orders.sql）
function fireMemberEmail(env){fetch(env.SUPABASE_URL+'/functions/v1/member-email',{method:'POST',headers:{Authorization:'Bearer '+env.SUPABASE_SERVICE_ROLE_KEY,'Content-Type':'application/json'},body:'{}'}).catch(()=>{});}
async function markPaid(env, orderNo, transactionId) {
  const r = await sbRpc(env, 'pay_mark_paid',
    { p_order_no: orderNo, p_transaction_id: transactionId || '' });
  if (r && r.ok && !r.alreadyPaid) {
    // 会员到账邮箱通知 (失败不挡开通, 队列里下次触发重试)
    fetch(env.SUPABASE_URL + '/functions/v1/member-email', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + env.SUPABASE_SERVICE_ROLE_KEY,
        'Content-Type': 'application/json' },
      body: '{}',
    }).catch(() => {});
  }
  return r;
}

// 回调地址 = 本函数地址去掉路由后缀，如 .../functions/v1/aimely-pay + /pay/notify
function notifyBase(req) {
  const u = new URL(req.url);
  return u.origin + u.pathname.replace(/\/(pay|alipay|vpay)\/(create|query|notify)$/, '');
}

async function handleCreate(env, req, body) {
  const planId = body.plan, plan = PLANS[planId];
  const coupleCode = String(body.coupleCode || '').trim();
  const loginCode = String(body.loginCode || '').trim();
  if (!plan) return fail('套餐不存在');
  if (!/^\d{6}$/.test(coupleCode)) return fail('情侣码是 6 位数字，在 App「我的」里查看');
  if (!loginCode) return fail('登录状态失效，重新打开小程序再试，没有扣款');
  if (!(await checkCoupleCode(env, coupleCode))) {
    return fail('这个情侣码不存在，或还没在 App 里绑定成功。先回 App 核对情侣码、确认两个人已绑定，再回来开通。没有扣款');
  }
  // wx.login 的 code 换 openid（AppSecret 只在 Worker）
  const sessUrl = 'https://api.weixin.qq.com/sns/jscode2session?appid=' +
    encodeURIComponent(env.WX_PAY_APP_ID) + '&secret=' +
    encodeURIComponent(env.WX_APP_SECRET) + '&js_code=' +
    encodeURIComponent(loginCode) + '&grant_type=authorization_code';
  const sess = await (await fetch(sessUrl)).json().catch(() => ({}));
  if (!sess.openid) return fail('微信登录校验失败，重新打开小程序再试，没有扣款');

  const orderNo = 'XF' + Date.now() +
    String(crypto.getRandomValues(new Uint16Array(1))[0] % 9000 + 1000);
  await sb(env, '/rest/v1/pay_orders', {
    method: 'POST', headers: { Prefer: 'return=minimal' },
    body: JSON.stringify({
      order_no: orderNo, openid: sess.openid, couple_code: coupleCode,
      plan: planId, price_fen: plan.priceFen, status: 'pending',
    }),
  });
  const notifyUrl = env.WX_PAY_NOTIFY_URL ||
    notifyBase(req) + '/pay/notify';
  const pre = await wxRequest(env, 'POST', '/v3/pay/transactions/jsapi', {
    appid: env.WX_PAY_APP_ID, mchid: env.WX_PAY_MCH_ID,
    description: plan.name, out_trade_no: orderNo, notify_url: notifyUrl,
    amount: { total: plan.priceFen, currency: 'CNY' },
    payer: { openid: sess.openid },
  });
  if (!pre.prepay_id) return fail('微信下单失败，没有扣款，稍后重试');
  const ts = Math.floor(Date.now() / 1000).toString(), n = nonce();
  const paySign = await rsaSign(env,
    [env.WX_PAY_APP_ID, ts, n, `prepay_id=${pre.prepay_id}`].join('\n') + '\n');
  return json({
    ok: true, orderNo,
    payment: { timeStamp: ts, nonceStr: n, package: `prepay_id=${pre.prepay_id}`,
      signType: 'RSA', paySign },
  });
}

async function handleQuery(env, body) {
  const orderNo = String(body.orderNo || '').trim();
  if (!orderNo) return fail('订单号为空');
  const rows = await sb(env,
    '/rest/v1/pay_orders?order_no=eq.' + encodeURIComponent(orderNo) +
    '&select=order_no,plan,price_fen,status,member_until&limit=1');
  if (!rows || !rows.length) return fail('订单不存在');
  let order = rows[0];
  if (order.status !== 'paid') { // 回调没到就主动查微信补开通
    try {
      const t = await wxRequest(env, 'GET',
        `/v3/pay/transactions/out-trade-no/${orderNo}?mchid=${env.WX_PAY_MCH_ID}`);
      if (t.trade_state === 'SUCCESS' && t.amount && t.amount.total === order.price_fen) {
        const r = await markPaid(env, orderNo, t.transaction_id);
        if (r && r.ok) order = { ...order, status: 'paid', member_until: r.memberUntil };
      }
    } catch (_) { /* 查不到就等回调/下轮轮询 */ }
  }
  return json({ ok: true, paid: order.status === 'paid',
    memberUntil: fmtDate(order.member_until) });
}

async function handleNotify(env, req) {
  // 微信回调：AES-256-GCM 解密（APIv3 密钥只有商户和微信知道，解得开即验真），
  // 再核商户号与金额，幂等开通。失败回 FAIL 让微信重试。
  try {
    const event = await req.json();
    const { ciphertext, nonce: n, associated_data } = event.resource || {};
    if (!ciphertext || !n) throw new Error('回调格式不对');
    const key = await crypto.subtle.importKey('raw',
      new TextEncoder().encode(env.WX_PAY_API_V3_KEY), 'AES-GCM', false, ['decrypt']);
    const plain = await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv: new TextEncoder().encode(n),
        additionalData: associated_data ? new TextEncoder().encode(associated_data) : undefined },
      key, Uint8Array.from(atob(ciphertext), c => c.charCodeAt(0)));
    const t = JSON.parse(new TextDecoder().decode(plain));
    if (t.trade_state === 'SUCCESS' && t.mchid === env.WX_PAY_MCH_ID) {
      const rows = await sb(env,
        '/rest/v1/pay_orders?order_no=eq.' + encodeURIComponent(t.out_trade_no) +
        '&select=price_fen&limit=1');
      if (rows && rows.length && t.amount && t.amount.total === rows[0].price_fen) {
        await markPaid(env, t.out_trade_no, t.transaction_id);
      }
    }
    return json({ code: 'SUCCESS', message: '成功' });
  } catch (err) {
    return json({ code: 'FAIL', message: String((err && err.message) || err) }, 500);
  }
}


// ---- 小程序虚拟支付(道具直购) ----
// 开通后在MP虚拟支付基本配置取 OfferID/现网AppKey,道具管理建3个道具并发布:
// plus_month 1200分 / plus_season 3000分 / plus_year 9800分 / plus_trial_1d 1分(可用env覆盖ID)
const vpayConfigured=env=>!!(env.WX_VPAY_OFFER_ID&&env.WX_VPAY_APP_KEY&&env.WX_APP_SECRET&&env.SUPABASE_URL&&env.SUPABASE_SERVICE_ROLE_KEY);
const productId=(env,planId)=>env['WX_VPAY_PRODUCT_'+planId.toUpperCase()]||VPAY_PRODUCT[planId]||('aimely_'+planId);
async function hmacHex(key,msg){
 const k=await crypto.subtle.importKey('raw',new TextEncoder().encode(key),{name:'HMAC',hash:'SHA-256'},false,['sign']);
 const sig=await crypto.subtle.sign('HMAC',k,new TextEncoder().encode(msg));
 return [...new Uint8Array(sig)].map(b=>b.toString(16).padStart(2,'0')).join('');
}
async function code2session(env,loginCode){
 const u='https://api.weixin.qq.com/sns/jscode2session?appid='+encodeURIComponent(env.WX_PAY_APP_ID)+'&secret='+encodeURIComponent(env.WX_APP_SECRET)+'&js_code='+encodeURIComponent(loginCode)+'&grant_type=authorization_code';
 return await (await fetch(u)).json().catch(()=>({}));
}
async function handleVpayCreate(env,body){
 if(!vpayConfigured(env))return fail('虚拟支付还没开通配置好，现在付不了款，也不会扣款。请稍后再试，或进官方 QQ 群 1109731425 联系管理员');
 const planId=body.plan,plan=PLANS[planId],coupleCode=String(body.coupleCode||'').trim(),loginCode=String(body.loginCode||'').trim();
 if(!plan)return fail('套餐不存在');
 if(!/^\d{6}$/.test(coupleCode))return fail('情侣码是 6 位数字，在 App「我的」里查看');
 if(!loginCode)return fail('登录状态失效，重新打开小程序再试，没有扣款');
 if(!(await checkCoupleCode(env,coupleCode)))return fail('这个情侣码不存在，或还没在 App 里绑定成功。先回 App 核对情侣码、确认两个人已绑定，再回来开通。没有扣款');
 const sess=await code2session(env,loginCode);
 if(!sess.openid||!sess.session_key)return fail('微信登录校验失败，重新打开小程序再试，没有扣款');
 const orderNo='XV'+Date.now()+String(crypto.getRandomValues(new Uint16Array(1))[0]%9000+1000);
 await sb(env,'/rest/v1/pay_orders',{method:'POST',headers:{Prefer:'return=minimal'},body:JSON.stringify({order_no:orderNo,openid:sess.openid,couple_code:coupleCode,plan:planId,price_fen:plan.priceFen,status:'pending'})});
 const signData=JSON.stringify({offerId:String(env.WX_VPAY_OFFER_ID),buyQuantity:1,env:0,currencyType:'CNY',productId:productId(env,planId),goodsPrice:plan.priceFen,outTradeNo:orderNo,attach:coupleCode});
 const paySig=await hmacHex(env.WX_VPAY_APP_KEY,'requestVirtualPayment&'+signData);
 const signature=await hmacHex(sess.session_key,signData);
 return json({ok:true,orderNo,payment:{signData,paySig,signature,mode:'short_series_goods'}});
}
async function accessToken(env){
 const u='https://api.weixin.qq.com/cgi-bin/token?grant_type=client_credential&appid='+encodeURIComponent(env.WX_PAY_APP_ID)+'&secret='+encodeURIComponent(env.WX_APP_SECRET);
 const r=await (await fetch(u)).json().catch(()=>({}));return r.access_token||'';
}
async function handleVpayQuery(env,body){
 const orderNo=String(body.orderNo||'').trim();if(!orderNo)return fail('订单号为空');
 const rows=await sb(env,'/rest/v1/pay_orders?order_no=eq.'+encodeURIComponent(orderNo)+'&select=order_no,openid,plan,price_fen,status,member_until&limit=1');
 if(!rows||!rows.length)return fail('订单不存在');
 let order=rows[0];
 if(order.status!=='refunded'&&vpayConfigured(env)){
  try{
   const token=await accessToken(env);
   const postBody=JSON.stringify({openid:order.openid,env:0,order_id:orderNo});
   const paySig=await hmacHex(env.WX_VPAY_APP_KEY,'/xpay/query_order&'+postBody);
   const res=await fetch('https://api.weixin.qq.com/xpay/query_order?access_token='+encodeURIComponent(token)+'&pay_sig='+paySig,{method:'POST',headers:{'Content-Type':'application/json'},body:postBody});
   const t=await res.json().catch(()=>({}));
   const o=t.order||t.data||t;
   const paidFen=o.paid_fee??o.actual_price??o.goods_price;
   const refundFen=Number(o.refund_fee||0)||((o.status===5||o.status===8||o.order_status===5||o.order_status===8)?order.price_fen:0)
     ||(o.left_fee!==undefined&&paidFen!==undefined?Math.max(0,Number(paidFen)-Number(o.left_fee)):0);
   if(order.status==='paid'&&refundFen>0){
     const r=await sbRpc(env,'auto_refund_revoke',{p_order_no:orderNo,p_refund_fen:refundFen,p_channel:'wechat_vpay'});
     if(r&&r.ok){order={...order,status:'refunded',member_until:r.memberUntilAfter||order.member_until};if(!r.alreadyHandled)fireMemberEmail(env);}
   }else if(order.status!=='paid'&&(o.status===2||o.status===3||o.status===4||o.order_status===2||o.trade_state==='SUCCESS'||o.paid===true)&&paidFen!==undefined&&Number(paidFen)===order.price_fen){
     const r=await markPaid(env,orderNo,o.wx_order_id||o.transaction_id||'');
     if(r&&r.ok)order={...order,status:'paid',member_until:r.memberUntil};
   }
  }catch(_){}
 }
 return json({ok:true,paid:order.status==='paid',refunded:order.status==='refunded',memberUntil:fmtDate(order.member_until)});
}
// 发货推送:消息推送配置指向本地址,Token验签(可选WX_MSG_TOKEN),JSON/XML双格式
async function handleVpayNotify(env,req){
 const url=new URL(req.url);
 if(req.method==='GET'){ // 消息推送URL校验
   const token=env.WX_MSG_TOKEN||'';const ts=url.searchParams.get('timestamp')||'',nonce2=url.searchParams.get('nonce')||'',sig=url.searchParams.get('signature')||'';
   if(token){const buf=await crypto.subtle.digest('SHA-1',new TextEncoder().encode([token,ts,nonce2].sort().join('')));const hex=[...new Uint8Array(buf)].map(b=>b.toString(16).padStart(2,'0')).join('');if(hex!==sig)return new Response('fail',{status:403});}
   return new Response(url.searchParams.get('echostr')||'');
 }
 // POST发货推送必须验签, 未配WX_MSG_TOKEN一律不发放(fail-closed, 防伪造推送白开通)
 const token2=env.WX_MSG_TOKEN||'';
 if(!token2)return json({ErrCode:1,ErrMsg:'msg token not configured'},500);
 const ts2=url.searchParams.get('timestamp')||'',nonce3=url.searchParams.get('nonce')||'',sig2=url.searchParams.get('signature')||'';
 const buf2=await crypto.subtle.digest('SHA-1',new TextEncoder().encode([token2,ts2,nonce3].sort().join('')));
 const hex2=[...new Uint8Array(buf2)].map(b=>b.toString(16).padStart(2,'0')).join('');
 if(!sig2||hex2!==sig2)return json({ErrCode:1,ErrMsg:'bad signature'},403);
 const text=await req.text();let ev={};
 try{ev=JSON.parse(text);}catch(_){
   const get=tag=>{const m=text.match(new RegExp('<'+tag+'>(?:<!\\[CDATA\\[)?([\\s\\S]*?)(?:\\]\\]>)?</'+tag+'>'));return m?m[1]:'';};
   ev={Event:get('Event'),OpenId:get('OpenId'),OutTradeNo:get('OutTradeNo'),MchOrderId:get('MchOrderId'),RefundFee:Number(get('RefundFee')||0),RetCode:Number(get('RetCode')||0),GoodsInfo:{ProductId:get('ProductId'),ActualPrice:Number(get('ActualPrice')||0),Attach:get('Attach')},WeChatPayInfo:{MchOrderNo:get('MchOrderNo'),TransactionId:get('TransactionId')}};
 }
 try{
  if(ev.Event==='xpay_refund_notify'){
   const ono=ev.MchOrderId||ev.OutTradeNo||ev.mch_order_id||ev.out_trade_no;
   const refundFen=Number(ev.RefundFee??ev.refund_fee??0);
   const retOk=ev.RetCode===undefined||ev.RetCode===null||Number(ev.RetCode)===0;
   if(ono&&refundFen>0&&retOk){
     const rows=await sb(env,'/rest/v1/pay_orders?order_no=eq.'+encodeURIComponent(ono)+'&select=price_fen,openid,status&limit=1');
     if(rows&&rows.length&&rows[0].status==='paid'&&(!ev.OpenId||ev.OpenId===rows[0].openid)&&refundFen<=rows[0].price_fen){
       const rr=await sbRpc(env,'auto_refund_revoke',{p_order_no:ono,p_refund_fen:refundFen,p_channel:'wechat_vpay'});if(rr&&rr.ok&&!rr.alreadyHandled)fireMemberEmail(env);
     }
   }
  }
  if(ev.Event==='xpay_goods_deliver_notify'&&ev.OutTradeNo){
   const rows=await sb(env,'/rest/v1/pay_orders?order_no=eq.'+encodeURIComponent(ev.OutTradeNo)+'&select=price_fen,openid,plan&limit=1');
   const actual=ev.GoodsInfo&&(ev.GoodsInfo.ActualPrice??ev.GoodsInfo.actual_price);
   const prod=ev.GoodsInfo&&(ev.GoodsInfo.ProductId??ev.GoodsInfo.product_id);
   if(rows&&rows.length&&actual!==undefined&&actual!==null&&Number(actual)===rows[0].price_fen&&ev.OpenId&&ev.OpenId===rows[0].openid&&(!prod||prod===productId(env,rows[0].plan))){
     await markPaid(env,ev.OutTradeNo,(ev.WeChatPayInfo&&(ev.WeChatPayInfo.TransactionId||ev.WeChatPayInfo.MchOrderNo))||'');
   }
  }
  return json({ErrCode:0,ErrMsg:'success'});
 }catch(_){return json({ErrCode:1,ErrMsg:'fail'},500);}
}


// ---- 支付宝 APP 支付 ----
const alipayConfigured = env =>
  !!(env.ALIPAY_APP_ID && env.ALIPAY_PRIVATE_KEY && env.ALIPAY_PUBLIC_KEY &&
     env.SUPABASE_URL && env.SUPABASE_SERVICE_ROLE_KEY);
const alipaySignContent = params => Object.keys(params)
  .filter(k => k !== 'sign' && params[k] !== undefined && params[k] !== '')
  .sort().map(k => `${k}=${params[k]}`).join('&');
function shanghaiTimestamp() {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
  }).formatToParts(new Date()).reduce((a, x) => (a[x.type] = x.value, a), {});
  return `${parts.year}-${parts.month}-${parts.day} ${parts.hour}:${parts.minute}:${parts.second}`;
}
async function alipayParams(env, method, bizContent, notifyUrl) {
  const params = {
    app_id: env.ALIPAY_APP_ID,
    method,
    format: 'JSON',
    charset: 'utf-8',
    sign_type: 'RSA2',
    timestamp: shanghaiTimestamp(),
    version: '1.0',
    biz_content: JSON.stringify(bizContent),
  };
  if (notifyUrl) params.notify_url = notifyUrl;
  params.sign = await rsaSignWith(env.ALIPAY_PRIVATE_KEY, alipaySignContent(params));
  return params;
}
const alipayOrderInfo = params => Object.keys(params).sort()
  .map(k => `${k}=${encodeURIComponent(params[k])}`).join('&');

async function handleAlipayCreate(env, req, body) {
  if (!alipayConfigured(env)) {
    return fail('支付宝支付还没配置好，现在付不了款，也不会扣款。可以先用微信支付，或进官方 QQ 群 1109731425 联系管理员');
  }
  const planId = body.plan, plan = PLANS[planId];
  const coupleCode = String(body.coupleCode || '').trim();
  if (!plan) return fail('套餐不存在');
  if (!/^\d{6}$/.test(coupleCode)) return fail('情侣码是 6 位数字，在 App「我的」里查看');
  if (!(await checkCoupleCode(env, coupleCode))) {
    return fail('这个情侣码不存在，或还没在 App 里绑定成功。先确认两个人已绑定，再回来开通。没有扣款');
  }
  const orderNo = 'XA' + Date.now() +
    String(crypto.getRandomValues(new Uint16Array(1))[0] % 9000 + 1000);
  await sb(env, '/rest/v1/pay_orders', {
    method: 'POST', headers: { Prefer: 'return=minimal' },
    body: JSON.stringify({
      order_no: orderNo, openid: 'alipay:' + coupleCode,
      couple_code: coupleCode, plan: planId,
      price_fen: plan.priceFen, status: 'pending',
    }),
  });
  const notifyUrl = env.ALIPAY_NOTIFY_URL ||
    notifyBase(req) + '/alipay/notify';
  const params = await alipayParams(env, 'alipay.trade.app.pay', {
    out_trade_no: orderNo,
    total_amount: (plan.priceFen / 100).toFixed(2),
    subject: plan.name,
    product_code: 'QUICK_MSECURITY_PAY',
    timeout_express: '30m',
    passback_params: encodeURIComponent(coupleCode),
  }, notifyUrl);
  return json({ ok: true, orderNo, appId: env.ALIPAY_APP_ID,
    orderInfo: alipayOrderInfo(params) });
}

async function verifyAlipay(env, params) {
  const sign = params.sign;
  if (!sign) return false;
  const content = alipaySignContent(
    Object.fromEntries(Object.entries(params).filter(([k]) => k !== 'sign_type')));
  try {
    const key = await importRsaKey(env.ALIPAY_PUBLIC_KEY, 'verify');
    return await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key,
      Uint8Array.from(atob(sign), c => c.charCodeAt(0)),
      new TextEncoder().encode(content));
  } catch (_) { return false; }
}

async function handleAlipayNotify(env, req) {
  // 支付宝要求成功回纯文本 success；验签/金额/状态任一不对回 failure 让其重试。
  const text = await req.text();
  const params = Object.fromEntries(new URLSearchParams(text));
  if (!alipayConfigured(env) || params.app_id !== env.ALIPAY_APP_ID ||
      !(await verifyAlipay(env, params))) {
    return new Response('failure', { status: 400 });
  }
  if (params.trade_status === 'TRADE_SUCCESS' ||
      params.trade_status === 'TRADE_FINISHED') {
    const rows = await sb(env,
      '/rest/v1/pay_orders?order_no=eq.' + encodeURIComponent(params.out_trade_no || '') +
      '&select=price_fen&limit=1');
    const paidFen = Math.round(parseFloat(params.total_amount || '0') * 100);
    if (!rows || !rows.length || paidFen !== rows[0].price_fen) {
      return new Response('failure', { status: 400 });
    }
    await markPaid(env, params.out_trade_no, params.trade_no || '');
  }
  return new Response('success');
}

async function handleAlipayQuery(env, body) {
  const orderNo = String(body.orderNo || '').trim();
  if (!orderNo) return fail('订单号为空');
  const rows = await sb(env,
    '/rest/v1/pay_orders?order_no=eq.' + encodeURIComponent(orderNo) +
    '&select=order_no,plan,price_fen,status,member_until&limit=1');
  if (!rows || !rows.length) return fail('订单不存在');
  let order = rows[0];
  if (order.status !== 'paid' && alipayConfigured(env)) {
    try {
      const params = await alipayParams(env, 'alipay.trade.query',
        { out_trade_no: orderNo });
      const res = await fetch('https://openapi.alipay.com/gateway.do', {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded;charset=utf-8' },
        body: new URLSearchParams(params).toString(),
      });
      const data = await res.json().catch(() => ({}));
      const t = data.alipay_trade_query_response || {};
      const paidFen = Math.round(parseFloat(t.total_amount || '0') * 100);
      if ((t.trade_status === 'TRADE_SUCCESS' ||
           t.trade_status === 'TRADE_FINISHED') && paidFen === order.price_fen) {
        const r = await markPaid(env, orderNo, t.trade_no || '');
        if (r && r.ok) order = { ...order, status: 'paid', member_until: r.memberUntil };
      }
    } catch (_) { /* 查不到就等异步回调 */ }
  }
  return json({ ok: true, paid: order.status === 'paid',
    memberUntil: fmtDate(order.member_until) });
}

function getEnv() {
  const e = (typeof Deno !== 'undefined' && Deno.env && Deno.env.toObject)
    ? Deno.env.toObject()
    : (typeof process !== 'undefined' ? process.env : {});
  return {
    ...e,
    WX_PAY_APP_ID: e.WX_PAY_APP_ID || 'wxdeba6931130eaed3',
    SUPABASE_URL: e.SUPABASE_URL || 'https://jduouhfpbcocthcgrvhd.supabase.co',
  };
}

async function handler(req) {
  const env = getEnv();
  const path = new URL(req.url).pathname;
  const route = ['/health', '/pay/create', '/pay/query', '/pay/notify',
    '/vpay/create', '/vpay/query', '/vpay/notify',
    '/alipay/create', '/alipay/query', '/alipay/notify']
    .find(r => path.endsWith(r));
  if (route === '/health') {
    return json({ ok: true, configured: configured(env), vpayConfigured: vpayConfigured(env), alipayConfigured: alipayConfigured(env) });
  }
  if (route === '/vpay/notify') return await handleVpayNotify(env, req);
  if (req.method !== 'POST') return fail('只支持 POST', 405);
  try {
    if (route === '/alipay/notify') return await handleAlipayNotify(env, req);
    const body = await req.json().catch(() => ({}));
    if (route === '/alipay/create') return await handleAlipayCreate(env, req, body);
    if (route === '/alipay/query') return await handleAlipayQuery(env, body);
    if (route === '/vpay/create') return await handleVpayCreate(env, body);
    if (route === '/vpay/query') return await handleVpayQuery(env, body);
    if (!configured(env)) {
      return fail('支付服务还没配置好（服务端密钥未配齐），现在付不了款，也不会扣款。请稍后再试，或进官方 QQ 群 1109731425 联系管理员');
    }
    if (route === '/pay/notify') return await handleNotify(env, req);
    if (route === '/pay/create') return await handleCreate(env, req, body);
    if (route === '/pay/query') return await handleQuery(env, body);
    return fail('接口不存在', 404);
  } catch (err) {
    const msg = String((err && err.message) || err);
    return fail(/[\u4e00-\u9fa5]/.test(msg) ? msg
      : '支付服务暂时不可用，没有扣款，稍后重试');
  }
}

if (typeof Deno !== 'undefined' && Deno.serve) Deno.serve(handler);
export { handler };
