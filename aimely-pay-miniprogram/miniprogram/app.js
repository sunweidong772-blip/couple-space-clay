App({
  onLaunch(options) {
    // 全局站酷快乐体子集（按全部页面用字裁剪，约50KB），托管 Supabase 公开桶；
    // 加载失败自动回退系统字体，不白屏。真机需在 MP 后台把 supabase.co 加进 downloadFile 合法域名。
    if (wx.loadFontFace) {
      wx.loadFontFace({
        family: 'ZCOOLKuaiLe',
        source: 'url("https://jduouhfpbcocthcgrvhd.supabase.co/storage/v1/object/public/downloads/ZCOOLKuaiLe-subset.woff2")',
        global: true,
        success: () => {},
        fail: () => {}
      });
    }
    // App 跳转/扫码进来时带情侣码：?coupleCode=123456 或 scene=123456（6 位数字）
    const q = (options && options.query) || {};
    const code = q.coupleCode || q.scene || '';
    if (code) wx.setStorageSync('coupleCode', decodeURIComponent(code).replace(/\D/g, '').slice(0, 6));
  }
});
