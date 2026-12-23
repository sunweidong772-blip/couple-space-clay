// 只负责开通会员的小程序：虚拟商品走官方微信小程序虚拟支付
// （安卓端微信支付 / iOS 端 Apple 支付），道具在虚拟支付后台创建发布。
// 不需要微信开放平台移动应用认证（约300元），也不需要支付宝。
module.exports = {
  // 真收款：调 Supabase Edge Function 下单/查单（免费额度，不用腾讯云开发月费），
  // 下单后前端调 wx.requestVirtualPayment 拉起官方虚拟支付，无演示模式。
  // 此域名已在 MP 后台 request 合法域名里。
  // 原 Cloudflare workers.dev 域名国内被 DNS 污染、手机连不上，已弃用。
  PAY_API_BASE: 'https://jduouhfpbcocthcgrvhd.supabase.co/functions/v1/aimely-pay',
  // 情侣码校验：查 App 后端（Supabase）里是否真有这个已绑定的情侣码。
  // publishable key 是公开客户端 key（与 App 内置的同一把），只能调校验 RPC，
  // 校验函数只回「存在且已绑定」与否，不回任何用户资料。
  // 上线前须在 MP 后台把下面域名加进 request 合法域名。
  SUPABASE_URL: 'https://jduouhfpbcocthcgrvhd.supabase.co',
  SUPABASE_KEY: 'sb_publishable_8Bfuno5NA5yiZwVbQBU6Hw_3uJ10yg6',
  // 价格只作展示，服务端 Worker 里有一份权威价格，前端改价无效
  // 套餐名与 App Aimely Plus 一致：初心月 / 心动季 / 四季
  PLANS: [
    { id: 'month', name: '初心月', priceFen: 1200, days: 30, desc: '月卡·30天' },
    { id: 'quarter', name: '心动季', priceFen: 3000, days: 90, desc: '季卡·90天·约10/月', tag: '推荐' },
    { id: 'year', name: '四季', priceFen: 9800, days: 365, desc: '年卡·365天·约8.2/月' },
    { id: 'trial', name: '体验1天', priceFen: 1, days: 1, desc: '体验·1天·先试后买' }
  ]
};
