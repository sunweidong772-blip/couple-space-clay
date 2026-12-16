# 情侣空间

公开使用的双人空间 App（Flutter，Android 为主）：对标 QQ 情侣空间，融合在线点菜（今天吃什么）、
心动日常、自动报备、实时定位与轨迹、纪念日、锁屏状态、一键锁机 / 实时截屏 / 实时语音 /
一起看片、紧急联系、双人同步码绑定。

UI 奶油风，基于开源设计库：
- clay_ui（BSD 3-Clause，wenkaifan0720）粘土拟态组件与动画
- Hux UI（MIT，lofidesigner）按钮 / 输入 / 头像 / 卡片 / 弹窗

许可详见 NOTICE.md。

一起看片为真同步功能：双方输入同一房间码（默认同步码），经公开 MQTT 服务器
broker.emqx.io 同步选片、播放/暂停/拖进度、弹幕与聊天；视频为 mp4/m3u8 直链，
预置 Blender 开源电影。其余页面仍为本地演示数据；真定位、自动报备、App 使用
统计、锁机截屏需接后端并经双方系统授权后开通。

构建：GitHub Actions（.github/workflows/build.yml）自动打 release APK。
