const config = require('../../utils/config');
const { checkCoupleCode } = require('../../utils/couple');
const { isIOS, canVirtualPay, VIRTUAL_PAY_UNSUPPORTED } = require('../../utils/platform');

// iOS 端隐藏体验1天档（0.01 元不符合 iOS 虚拟支付价格档位），默认选初心月；
// 安卓端保留体验档，默认选心动季。外部带 plan=trial 进 iOS 时也回落初心月。
function visiblePlans(ios) {
  return config.PLANS
    .filter(p => !(ios && p.id === 'trial'))
    .map(p => ({ ...p, priceYuan: (p.priceFen / 100).toFixed(2).replace(/\.00$/, '') }));
}
Page({
  data: {
    plans: [], isIOS: false, planLine: '', selected: 'quarter',
    coupleCode: '', err: '', busy: false,
    summaryName: '', summaryDesc: '', summaryPrice: ''
  },
  _summary(id) {
    const p = this.data.plans.find(x => x.id === id)
      || this.data.plans.find(x => x.id === (this.data.isIOS ? 'month' : 'quarter'))
      || this.data.plans[0];
    this.setData({
      selected: p.id, summaryName: p.name, summaryDesc: p.desc,
      summaryPrice: (p.priceFen / 100).toFixed(2).replace(/\.00$/, '')
    });
  },
  onLoad(q) {
    const ios = isIOS();
    const plans = visiblePlans(ios);
    const c = (q && q.coupleCode) || wx.getStorageSync('coupleCode') || '';
    const wanted = q && q.plan;
    const plan = plans.some(p => p.id === wanted) ? wanted : (ios ? 'month' : 'quarter');
    this.setData({
      isIOS: ios, plans,
      planLine: plans.map(p => p.name).join(' · '),
      coupleCode: String(c).replace(/\D/g, '').slice(0, 6)
    });
    this._summary(plan);
  },
  pick(e) { this._summary(e.currentTarget.dataset.id); },
  onCode(e) { this.setData({ coupleCode: e.detail.value.replace(/\D/g, '').slice(0, 6), err: '' }); },
  async next() {
    if (this.data.busy) return;
    if (!canVirtualPay()) { this.setData({ err: VIRTUAL_PAY_UNSUPPORTED }); return; }
    const code = this.data.coupleCode;
    this.setData({ busy: true, err: '' });
    try {
      const r = await checkCoupleCode(code);
      if (!r.ok) { this.setData({ err: r.msg }); return; }
      wx.setStorageSync('coupleCode', code);
      wx.navigateTo({ url: `/pages/pay/pay?plan=${this.data.selected}&coupleCode=${code}` });
    } finally { this.setData({ busy: false }); }
  }
});
