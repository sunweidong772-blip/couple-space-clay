// Aimely 微信客服页：App 内「微信客服」入口经明文 Scheme 跳到这里，
// 用户点官方客服按钮（open-type=contact）进入小程序客服会话，
// 会话由微信对话开放平台绑定的 Aimely 客服机器人接管，可转人工。
// 注意：客服会话只能在小程序内由用户点击按钮唤起，外部 App 不能直达会话。
Page({
  data: { sessionFrom: 'aimely-app-cs' },
  onLoad(options) {
    const from = (options && options.from) || 'app';
    this.setData({ sessionFrom: 'aimely-' + from + '-cs' });
  },
});
