// 情侣码校验：App 的情侣码是 6 位数字，且必须已在 App 里绑定成功。
// 随便填的数字（比如 123456）后端查不到已绑定记录，直接拦下，不进支付页。
const config = require('./config');

function checkCoupleCode(code) {
  return new Promise((resolve) => {
    if (!/^\d{6}$/.test(code || '')) {
      resolve({ ok: false, msg: '情侣码是 6 位数字，在 App「我的」里查看，填对了会员才能同步到你们空间' });
      return;
    }
    wx.request({
      url: config.SUPABASE_URL + '/rest/v1/rpc/check_couple_code',
      method: 'POST',
      header: {
        apikey: config.SUPABASE_KEY,
        Authorization: 'Bearer ' + config.SUPABASE_KEY,
        'Content-Type': 'application/json'
      },
      data: { p_code: code },
      timeout: 10000,
      success(res) {
        const r = res.data || {};
        if (res.statusCode === 200 && r.ok) { resolve({ ok: true }); return; }
        if (res.statusCode === 200) {
          resolve({ ok: false, msg: '这个情侣码不存在，或还没在 App 里绑定成功。先回 App「我的」核对情侣码、确认两个人已绑定，再回来开通' });
          return;
        }
        resolve({ ok: false, msg: '情侣码校验服务还没开通，请稍后再试，或进官方 QQ 群 1109731425 联系管理员' });
      },
      fail() {
        resolve({ ok: false, msg: '网络不太好，情侣码没校验成功。检查网络后重试，校验通过才会进支付页，不会乱扣款' });
      }
    });
  });
}

// 支付服务端在 Cloudflare Worker（免费），小程序用 wx.request 调它，
// 不再用腾讯云开发（发布后 19.9/月）。下单要 wx.login 的 code 换 openid。
const PAY_NOT_READY = '支付服务还没部署好，现在付不了款，也不会扣款。请稍后再试，或进官方 QQ 群 1109731425 联系管理员';

function payApi(path, data) {
  return new Promise((resolve, reject) => {
    wx.request({
      url: config.PAY_API_BASE + path, method: 'POST', data, timeout: 15000,
      header: { 'Content-Type': 'application/json' },
      success(res) {
        const r = res.data || {};
        if (res.statusCode === 200 && r.ok) { resolve(r); return; }
        reject(new Error(r.msg || PAY_NOT_READY));
      },
      fail() { reject(new Error('网络不太好，支付服务没连上。检查网络后重试，没有扣款')); }
    });
  });
}
function createOrder(plan, coupleCode) {
  return new Promise((resolve, reject) => {
    wx.login({
      success: r => payApi('/vpay/create',
        { loginCode: r.code, plan, coupleCode }).then(resolve, reject),
      fail: () => reject(new Error('微信登录失败，重新打开小程序再试，没有扣款'))
    });
  });
}
const queryOrder = orderNo => payApi('/vpay/query', { orderNo });

function friendlyPayError(e) {
  const msg = (e && (e.errMsg || e.message)) || '';
  if (/cancel/i.test(msg)) return '已取消支付，没有扣款';
  if (/requestVirtualPayment|requestPayment|payment/i.test(msg) && !/[\u4e00-\u9fa5]/.test(msg)) return '虚拟支付没拉起来，没有扣款。安卓端为微信支付、iOS端为Apple支付，请升级微信后重试，或进官方 QQ 群 1109731425 联系管理员';
  if (/[\u4e00-\u9fa5]/.test(msg)) return msg;
  return '虚拟支付未完成，没有扣款。稍后重试，或进官方 QQ 群 1109731425 联系管理员';
}

module.exports = { checkCoupleCode, createOrder, queryOrder, PAY_NOT_READY, friendlyPayError };
