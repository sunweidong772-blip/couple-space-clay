// 平台与虚拟支付能力探测：
// 虚拟商品统一走微信小程序虚拟支付（wx.requestVirtualPayment），
// 安卓端拉起微信支付、iOS 端拉起 Apple 支付；旧版微信不支持时先拦下提示升级，
// 不让用户填完情侣码才在支付环节失败。
function devicePlatform() {
  try {
    if (wx.getDeviceInfo) {
      const d = wx.getDeviceInfo() || {};
      if (d.platform) return String(d.platform).toLowerCase();
    }
  } catch (e) { /* 回退到 getSystemInfoSync */ }
  try {
    return String((wx.getSystemInfoSync() || {}).platform || '').toLowerCase();
  } catch (e) {
    return '';
  }
}
function isIOS() { return devicePlatform() === 'ios'; }
function canVirtualPay() {
  try { return !!(wx.canIUse && wx.canIUse('requestVirtualPayment')); }
  catch (e) { return false; }
}
const VIRTUAL_PAY_UNSUPPORTED = '当前微信版本不支持小程序虚拟支付，请升级微信后再开通，没有扣款';
module.exports = { devicePlatform, isIOS, canVirtualPay, VIRTUAL_PAY_UNSUPPORTED };
