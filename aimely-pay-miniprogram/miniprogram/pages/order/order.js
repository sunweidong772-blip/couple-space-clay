const config=require('../../utils/config');
const {checkCoupleCode}=require('../../utils/couple');
Page({
 data:{plans:config.PLANS.map(p=>({...p,priceYuan:(p.priceFen/100).toFixed(2).replace(/\.00$/,'')})),selected:'quarter',coupleCode:'',err:'',busy:false,summaryName:'',summaryDesc:'',summaryPrice:''},
 _summary(id){const p=config.PLANS.find(x=>x.id===id)||config.PLANS[1];this.setData({selected:p.id,summaryName:p.name,summaryDesc:p.desc,summaryPrice:(p.priceFen/100).toFixed(2).replace(/\.00$/,'')});},
 onLoad(q){const c=(q&&q.coupleCode)||wx.getStorageSync('coupleCode')||'';const plan=['month','quarter','year','trial'].includes(q&&q.plan)?q.plan:'quarter';this.setData({coupleCode:String(c).replace(/\D/g,'').slice(0,6)});this._summary(plan);},
 pick(e){this._summary(e.currentTarget.dataset.id);},
 onCode(e){this.setData({coupleCode:e.detail.value.replace(/\D/g,'').slice(0,6),err:''});},
 async next(){
   if(this.data.busy)return;
   const code=this.data.coupleCode;
   this.setData({busy:true,err:''});
   try{
     const r=await checkCoupleCode(code);
     if(!r.ok){this.setData({err:r.msg});return;}
     wx.setStorageSync('coupleCode',code);
     wx.navigateTo({url:`/pages/pay/pay?plan=${this.data.selected}&coupleCode=${code}`});
   }finally{this.setData({busy:false});}
 }
});
