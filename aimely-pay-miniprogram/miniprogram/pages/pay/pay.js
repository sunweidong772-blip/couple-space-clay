const config = require('../../utils/config');
const { checkCoupleCode, createOrder, friendlyPayError } = require('../../utils/couple');
const { isIOS, canVirtualPay, VIRTUAL_PAY_UNSUPPORTED } = require('../../utils/platform');
Page({
  data: { plan: {}, coupleCode: '', priceYuan: '', busy: false, err: '', isIOS: false },
  onLoad(q) {
    const ios = isIOS();
    // 体验1天档已下线全终端不售：直达支付页带 plan=trial 时回落默认档
    // （iOS 初心月 / 安卓心动季），与订单页隐藏一致，确认页会显示实际套餐价
    const wanted = q.plan === 'trial' ? (ios ? 'month' : 'quarter') : q.plan;
    const plan = config.PLANS.find(p => p.id === wanted) || config.PLANS[1];
    this.setData({
      plan, isIOS: ios,
      coupleCode: String(q.coupleCode || '').replace(/\D/g, '').slice(0, 6),
      priceYuan: (plan.priceFen / 100).toFixed(2)
    });
  },
  async pay() {
    if (this.data.busy) return;
    // 官方虚拟支付能力探测：旧版微信不支持时提示升级，不下单、不扣款
    if (!canVirtualPay()) { this.setData({ err: VIRTUAL_PAY_UNSUPPORTED }); return; }
    this.setData({ busy: true, err: '' });
    try {
      // 支付前再校验一遍情侣码（防绕过订单页直接进支付页乱填）
      const chk = await checkCoupleCode(this.data.coupleCode);
      if (!chk.ok) throw new Error(chk.msg);
      const r = await createOrder(this.data.plan.id, this.data.coupleCode);
      // 官方小程序虚拟支付：安卓端微信支付 / iOS 端 Apple 支付
      await new Promise((res, rej) => wx.requestVirtualPayment({ ...r.payment, success: res, fail: rej }));
      wx.redirectTo({ url: `/pages/result/result?orderNo=${r.orderNo}&plan=${this.data.plan.id}&coupleCode=${this.data.coupleCode}` });
    } catch (e) {
      this.setData({ err: friendlyPayError(e) });
    } finally { this.setData({ busy: false }); }
  }
});
