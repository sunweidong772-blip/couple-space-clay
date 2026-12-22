const config=require('../../utils/config');
const {queryOrder}=require('../../utils/couple');
Page({
 data:{paid:false,tip:'正在向微信确认支付结果…',orderNo:'',memberUntil:'',planName:'',planDays:'',coupleCode:''},
 onLoad(q){
   const plan=config.PLANS.find(p=>p.id===q.plan);
   this.setData({orderNo:q.orderNo||'',planName:plan?plan.name:'',planDays:plan?plan.days:'',coupleCode:q.coupleCode||''});
   this.poll(0);
 },
 async poll(n){
   try{
     const r=await queryOrder(this.data.orderNo);
     if(r.paid){this.setData({paid:true,memberUntil:r.memberUntil||'',tip:'会员已同步到你们的情侣空间，回到 App 即可看到；没刷新就关掉重开。'});return;}
   }catch(e){}
   if(n<10)setTimeout(()=>this.poll(n+1),2000);
   else this.setData({tip:'还没确认到结果。若已扣款别重复付，稍后回 App 查看，或凭订单号联系客服。'});
 },
 back(){wx.navigateBack({delta:2,fail:()=>wx.reLaunch({url:'/pages/order/order'})});}
});