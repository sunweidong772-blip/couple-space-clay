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


## v1.5.0 会员 / 365双人打卡 / 广告预留 / 支付入口
- 365双人打卡: 双方签到经情侣码同步, 连续/累计天数, 日历, 里程碑积分(7/30/100/365), 补签(会员免费/补签卡/50积分), 满365兑520积分(非现金承诺, 兑会员/抽奖资格, 奖池由广告会员收入覆盖)。
- 会员: 月卡¥12/季卡¥30/年卡¥98(定价方案), 权益免广告/补签免费/积分双倍等; 仅服务端支付回调验真后开通。
- 广告位预留: AdConfig.enabled=false, 首页/发现/打卡信息流占位+激励视频入口; 接穿山甲/优量汇填AppID与广告位ID后开启, 会员免广告。
- 支付入口: 微信/支付宝双入口已恢复, 进官方群购买兑换码保留为兜底。
  - 微信: 明文 URL Scheme 拉起收款小程序付款, 情侣码与套餐自动预填; 前提是收款小程序正式发布并在 MP 平台声明明文 Scheme 拉起 pages/order/order。Worker 回调验真开通后 App 自动同步会员。
  - 支付宝: App 调 Worker `POST /alipay/create` 拿服务端 RSA2 签名订单串, 官方 Android SDK `PayTask.payV2` 拉起支付宝; `POST /alipay/notify` 用支付宝公钥验签、核金额后幂等开通, `POST /alipay/query` 可查单补开通。私钥只放 Worker Secret。
  - 支付宝上线前置: GitHub Secrets 需补 `ALIPAY_APP_ID`（应用私钥/支付宝公钥已入 Secrets）后触发 deploy-worker 工作流, `/health` 的 `alipayConfigured` 应为 true; 开放平台应用网关填 Worker 的 `/alipay/notify` 地址。未配齐时 App 明确提示付不了款、不扣款。

## 发版清单（每版必做）

1. 先建 GitHub Release 传 `Aimely-vX.Y.Z.apk`，实测直链可下载；同时把同一 APK 放 `docs/download/Aimely-vX.Y.Z.apk`（删旧版文件），push 后工作流 `upload-apk-storage.yml` 自动传 Supabase 公开 bucket `downloads`，主线路用 `https://jduouhfpbcocthcgrvhd.supabase.co/storage/v1/object/public/downloads/Aimely-vX.Y.Z.apk`（supabase.co 国内真机可达；免费版 egress 5GB/月，42MB 包约 119 次下载，超额先警告后可能限制整个项目，下载量涨起来须迁蓝奏云/Gitee/魔搭等国内托管），再更新 `version.json`（build +1，`downloadUrl` 写 Supabase 直链，`downloadUrls` 依次 Supabase/官网/fastgit/ednovas/gh-proxy.org/官方直连；gh-proxy.com 实测 KB 级已弃用）。**禁用随机子域名镜像（如 xsadwsd.kdns.fr，2026-12-17 被手机浏览器标钓鱼欺诈）和跳转型镜像（如 tvv.tw→ghproxy.icu）。**
   国内免 VPN 更新链路：App 检查更新依次试 Supabase RPC `get_app_version` → gh-proxy.com 镜像 → jsDelivr(gcore/fastly/cdn) → gh.ddlc.top → raw 直连；APK 下载依次试 gh-proxy.com / gh.ddlc.top / gh-proxy.org 镜像 → 直连。发版后须在 Supabase 更新 `app_version` 表一行（见 `supabase/app_version.sql`），并 purge jsDelivr 缓存：https://purge.jsdelivr.net/gh/sunweidong772-blip/couple-space-clay@main/version.json
2. 同步产品主页 `docs/index.html`：下载链接、当前版本、更新日志新增本版完整条目（每版写全，不删旧版）。
3. 交付附已修复清单，未真机验证不称跑通。
