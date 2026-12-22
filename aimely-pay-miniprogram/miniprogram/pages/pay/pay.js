const config=require('../../utils/config');
const {checkCoupleCode,createOrder,friendlyPayError}=require('../../utils/couple');
Page({
 data:{plan:{},coupleCode:'',priceYuan:'',busy:false,err:''},
 onLoad(q){
   const plan=config.PLANS.find(p=>p.id===q.plan)||config.PLANS[1];
   this.setData({plan,coupleCode:String(q.coupleCode||'').replace(/\D/g,'').slice(0,6),priceYuan:(plan.priceFen/100).toFixed(2)});
 },
 async pay(){
   if(this.data.busy)return;
   this.setData({busy:true,err:''});
   try{
     // 支付前再校验一遍情侣码（防绕过订单页直接进支付页乱填）
     const chk=await checkCoupleCode(this.data.coupleCode);
     if(!chk.ok)throw new Error(chk.msg);
     const r=await createOrder(this.data.plan.id,this.data.coupleCode);
     await new Promise((res,rej)=>wx.requestVirtualPayment({...r.payment,success:res,fail:rej})); // 官方虚拟支付:安卓微信支付/iOS苹果支付
     wx.redirectTo({url:`/pages/result/result?orderNo=${r.orderNo}&plan=${this.data.plan.id}&coupleCode=${this.data.coupleCode}`});
   }catch(e){
     this.setData({err:friendlyPayError(e)});
   }finally{this.setData({busy:false});}
 }
});
