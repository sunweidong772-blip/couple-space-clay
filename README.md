# 情侣空间

公开使用的双人空间 App（Flutter，Android 为主）：对标 QQ 情侣空间，融合在线点菜（今天吃什么）、
心动日常、自动报备、实时定位与轨迹、纪念日、锁屏状态、一键锁机 / 实时截屏 / 实时语音 /
一起看片、紧急联系、双人同步码绑定。

UI 奶油风，基于开源设计库：
- clay_ui（BSD 3-Clause，wenkaifan0720）粘土拟态组件与动画
- Hux UI（MIT，lofidesigner）按钮 / 输入 / 头像 / 卡片 / 弹窗

许可详见 NOTICE.md。

配对码随机生成 6 位：一方生成发给另一半输入即绑定，绑定后一起看片自动配对
（不用再输房间码），经公开 MQTT 服务器 broker.emqx.io 同步选片/搜片
（archive.org 公开影视库）、播放/暂停/拖进度、弹幕与聊天；视频为 mp4/m3u8 直链。
绑定后还同步对方 WiFi 名（通用显示，非「家里 WiFi」）、电量、位置与自动报备，
锁机/截屏/语音请求实时发到对方手机。App 使用统计、锁机、截屏的系统级执行
需对方在授权中心开启对应系统授权。步数/天气/停留仍为示例排版。

构建：GitHub Actions（.github/workflows/build.yml）自动打 release APK。
