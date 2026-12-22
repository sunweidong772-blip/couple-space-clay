// Aimely 自动对账: 回调漏了自动查单补天数, 渠道退款核实后自动回收天数。
// 由 GitHub Actions 每 10 分钟带 service_role 调用; 用户不用找客服、不用手动补。
//  pending 订单 -> 向支付宝/微信查单, 已支付且金额对 -> pay_mark_paid 幂等发放
//  paid 支付宝/XV虚拟支付订单 -> 查单发现退款 -> auto_refund_revoke 按比例回收
const json=(o,s=200)=>new Response(JSON.stringify(o),{status:s,headers:{'Content-Type':'application/json'}});
const nonce=()=>[...crypto.getRandomValues(new Uint8Array(16))].map(b=>b.toString(16).padStart(2,'0')).join('');
function pemDer(pem){const b64=String(pem).replace(/\\n/g,'\n').replace(/-----BEGIN [^-]+-----/,'').replace(/-----END [^-]+-----/,'').replace(/\s/g,'');return Uint8Array.from(atob(b64),c=>c.charCodeAt(0));}
async function rsaSign(pem,msg){const k=await crypto.subtle.importKey('pkcs8',pemDer(pem).buffer,{name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['sign']);const sig=await crypto.subtle.sign('RSASSA-PKCS1-v1_5',k,new TextEncoder().encode(msg));return btoa(String.fromCharCode(...new Uint8Array(sig)));}
async function sb(env,path,opts={}){const r=await fetch(env.SUPABASE_URL+path,{...opts,headers:{apikey:env.SUPABASE_SERVICE_ROLE_KEY,Authorization:'Bearer '+env.SUPABASE_SERVICE_ROLE_KEY,'Content-Type':'application/json',...(opts.headers||{})}});const d=await r.json().catch(()=>null);if(!r.ok)throw new Error('db HTTP '+r.status);return d;}
const rpc=(env,fn,args)=>sb(env,'/rest/v1/rpc/'+fn,{method:'POST',body:JSON.stringify(args)});
async function markPaid(env,orderNo,tx){const r=await rpc(env,'pay_mark_paid',{p_order_no:orderNo,p_transaction_id:tx||''});
  if(r&&r.ok&&!r.alreadyPaid){fetch(env.SUPABASE_URL+'/functions/v1/member-email',{method:'POST',headers:{Authorization:'Bearer '+env.SUPABASE_SERVICE_ROLE_KEY,'Content-Type':'application/json'},body:'{}'}).catch(()=>{});}
  return r;}
// 支付宝查单
const aliContent=p=>Object.keys(p).filter(k=>k!=='sign'&&p[k]!==undefined&&p[k]!=='').sort().map(k=>`${k}=${p[k]}`).join('&');
function shTs(){const p=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Shanghai',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'}).formatToParts(new Date()).reduce((a,x)=>(a[x.type]=x.value,a),{});return `${p.year}-${p.month}-${p.day} ${p.hour}:${p.minute}:${p.second}`;}
async function alipayQuery(env,orderNo){
  const params={app_id:env.ALIPAY_APP_ID,method:'alipay.trade.query',format:'JSON',charset:'utf-8',sign_type:'RSA2',timestamp:shTs(),version:'1.0',biz_content:JSON.stringify({out_trade_no:orderNo})};
  params.sign=await rsaSign(env.ALIPAY_PRIVATE_KEY,aliContent(params));
  const res=await fetch('https://openapi.alipay.com/gateway.do',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded;charset=utf-8'},body:new URLSearchParams(params).toString()});
  const d=await res.json().catch(()=>({}));return d.alipay_trade_query_response||{};
}
// 微信 JSAPI 查单
async function wxQuery(env,orderNo){
  const path=`/v3/pay/transactions/out-trade-no/${orderNo}?mchid=${env.WX_PAY_MCH_ID}`;
  const ts=Math.floor(Date.now()/1000).toString(),n=nonce();
  const sig=await rsaSign(env.WX_PAY_PRIVATE_KEY,['GET',path,ts,n,''].join('\n')+'\n');
  const res=await fetch('https://api.mch.weixin.qq.com'+path,{headers:{Authorization:`WECHATPAY2-SHA256-RSA2048 mchid="${env.WX_PAY_MCH_ID}",nonce_str="${n}",signature="${sig}",timestamp="${ts}",serial_no="${env.WX_PAY_CERT_SERIAL}"`,Accept:'application/json'}});
  return await res.json().catch(()=>({}));
}
const hmacHex=async(key,msg)=>{const k=await crypto.subtle.importKey('raw',new TextEncoder().encode(key),{name:'HMAC',hash:'SHA-256'},false,['sign']);const sig=await crypto.subtle.sign('HMAC',k,new TextEncoder().encode(msg));return [...new Uint8Array(sig)].map(b=>b.toString(16).padStart(2,'0')).join('');};
async function vpayQuery(env,order){
  const appId=env.WX_PAY_APP_ID||'wxdeba6931130eaed3';
  const tu='https://api.weixin.qq.com/cgi-bin/token?grant_type=client_credential&appid='+encodeURIComponent(appId)+'&secret='+encodeURIComponent(env.WX_APP_SECRET);
  const token=((await (await fetch(tu)).json().catch(()=>({}))).access_token)||'';
  if(!token)throw new Error('wx token fail');
  const body=JSON.stringify({openid:order.openid,env:0,order_id:order.order_no});
  const paySig=await hmacHex(env.WX_VPAY_APP_KEY,'/xpay/query_order&'+body);
  const res=await fetch('https://api.weixin.qq.com/xpay/query_order?access_token='+encodeURIComponent(token)+'&pay_sig='+paySig,{method:'POST',headers:{'Content-Type':'application/json'},body});
  const t=await res.json().catch(()=>({}));
  if(t.errcode)throw new Error('xpay '+t.errcode+' '+(t.errmsg||''));
  return t.order||t.data||t;
}
async function handler(req){
  const env=(typeof Deno!=='undefined'&&Deno.env)?Deno.env.toObject():{};
  env.SUPABASE_URL=env.SUPABASE_URL||'https://jduouhfpbcocthcgrvhd.supabase.co';
  const auth=req.headers.get('Authorization')||'';
  if(!env.SUPABASE_SERVICE_ROLE_KEY||(auth!=='Bearer '+env.SUPABASE_SERVICE_ROLE_KEY&&auth!=='Bearer '+(env.RECONCILE_SECRET||'\0')))
    return json({ok:false,msg:'unauthorized'},401);
  const out={checked:0,granted:[],revoked:[],errors:[]};
  try{
    const since=new Date(Date.now()-7*864e5).toISOString();
    const pending=await sb(env,`/rest/v1/pay_orders?status=eq.pending&created_at=gte.${since}&select=order_no,price_fen&order=created_at.asc&limit=50`);
    for(const o of pending||[]){out.checked++;
      try{
        if(o.order_no.startsWith('XA')&&env.ALIPAY_APP_ID&&env.ALIPAY_PRIVATE_KEY){
          const t=await alipayQuery(env,o.order_no);
          const fen=Math.round(parseFloat(t.total_amount||'0')*100);
          if((t.trade_status==='TRADE_SUCCESS'||t.trade_status==='TRADE_FINISHED')&&fen===o.price_fen){
            const r=await markPaid(env,o.order_no,t.trade_no||'');
            if(r&&r.ok&&!r.alreadyPaid)out.granted.push(o.order_no);
          }
        }else if(o.order_no.startsWith('XF')&&env.WX_PAY_MCH_ID&&env.WX_PAY_PRIVATE_KEY){
          const t=await wxQuery(env,o.order_no);
          if(t.trade_state==='SUCCESS'&&t.amount&&t.amount.total===o.price_fen){
            const r=await markPaid(env,o.order_no,t.transaction_id||'');
            if(r&&r.ok&&!r.alreadyPaid)out.granted.push(o.order_no);
          }
        }
        else if(o.order_no.startsWith('XV')&&env.WX_APP_SECRET&&env.WX_VPAY_APP_KEY){
          const rows=await sb(env,'/rest/v1/pay_orders?order_no=eq.'+encodeURIComponent(o.order_no)+'&select=order_no,openid,price_fen&limit=1');
          const t=await vpayQuery(env,rows[0]);
          if([2,3,4].includes(t.status)&&Number(t.paid_fee)===o.price_fen){
            const r=await markPaid(env,o.order_no,t.wx_order_id||'');
            if(r&&r.ok&&!r.alreadyPaid)out.granted.push(o.order_no);
          }
        }
      }catch(e){out.errors.push(o.order_no+':'+String(e.message||e).slice(0,80));}
    }
    // 已支付支付宝订单退款核实 -> 自动回收(近30天)
    if(env.ALIPAY_APP_ID&&env.ALIPAY_PRIVATE_KEY){
      const since30=new Date(Date.now()-30*864e5).toISOString();
      const paid=await sb(env,`/rest/v1/pay_orders?status=eq.paid&order_no=like.XA*&created_at=gte.${since30}&select=order_no,price_fen&order=created_at.asc&limit=50`);
      for(const o of paid||[]){out.checked++;
        try{
          const t=await alipayQuery(env,o.order_no);
          const refundFen=Math.round(parseFloat(t.refund_amount||'0')*100);
          if(refundFen>0){
            const r=await rpc(env,'auto_refund_revoke',{p_order_no:o.order_no,p_refund_fen:refundFen,p_channel:'alipay'});
            if(r&&r.ok&&!r.alreadyHandled)out.revoked.push({orderNo:o.order_no,daysRevoked:r.daysRevoked});
          }
        }catch(e){out.errors.push(o.order_no+':'+String(e.message||e).slice(0,80));}
      }
    }
    // 已支付 XV 虚拟支付订单退款核实 -> 自动回收(近30天; 后台手动退款无推送时靠这里)
    if(env.WX_APP_SECRET&&env.WX_VPAY_APP_KEY){
      const since30=new Date(Date.now()-30*864e5).toISOString();
      const paid=await sb(env,`/rest/v1/pay_orders?status=eq.paid&order_no=like.XV*&created_at=gte.${since30}&select=order_no,openid,price_fen&order=created_at.asc&limit=50`);
      for(const o of paid||[]){out.checked++;
        try{
          const t=await vpayQuery(env,o);
          let refundFen=Number(t.refund_fee||0);
          if(!refundFen&&(t.status===5||t.status===8))refundFen=o.price_fen;
          if(!refundFen&&t.left_fee!==undefined&&t.paid_fee!==undefined)refundFen=Math.max(0,Number(t.paid_fee)-Number(t.left_fee));
          if(refundFen>0){
            const r=await rpc(env,'auto_refund_revoke',{p_order_no:o.order_no,p_refund_fen:refundFen,p_channel:'wechat_vpay'});
            if(r&&r.ok&&!r.alreadyHandled)out.revoked.push({orderNo:o.order_no,daysRevoked:r.daysRevoked,wxStatus:t.status});
          }
        }catch(e){out.errors.push(o.order_no+':'+String(e.message||e).slice(0,80));}
      }
    }
  }catch(e){out.errors.push(String(e.message||e).slice(0,120));}
  try{await fetch(env.SUPABASE_URL+'/functions/v1/member-email',{method:'POST',headers:{Authorization:'Bearer '+env.SUPABASE_SERVICE_ROLE_KEY,'Content-Type':'application/json'},body:'{}'});}catch(_){}
  return json({ok:true,...out});
}
if(typeof Deno!=='undefined'&&Deno.serve)Deno.serve(handler);
export{handler};
