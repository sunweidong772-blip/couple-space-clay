// Aimely 自动对账: 回调漏了自动查单补天数, 渠道退款核实后自动回收天数。
// 由 GitHub Actions 每 10 分钟带 service_role 调用; 用户不用找客服、不用手动补。
//  pending 订单 -> 向支付宝/微信查单, 已支付且金额对 -> pay_mark_paid 幂等发放
//  paid 支付宝订单 -> 查单发现 refund_amount>0 -> auto_refund_revoke 按比例回收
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
        // XV 虚拟支付: 发货推送+小程序查单已覆盖, 审核未过暂无订单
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
  }catch(e){out.errors.push(String(e.message||e).slice(0,120));}
  return json({ok:true,...out});
}
if(typeof Deno!=='undefined'&&Deno.serve)Deno.serve(handler);
export{handler};
