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
- 支付入口: 微信/支付宝双入口。
  - 微信: 明文 URL Scheme 拉起收款小程序(aimely-pay-miniprogram)付款, 免微信开放平台约300元移动应用认证; 前提是收款小程序正式发布并在 MP 平台声明明文 Scheme 拉起 pages/order/order, 付完手动切回 App, 会员经 MQTT 同步。
  - 支付宝: 可配置接入骨架, 构建时注入 --dart-define=ALIPAY_APP_ID 与 --dart-define=ALIPAY_ORDER_API(服务端下单接口); 未配置时弹框「支付宝App支付签约中, 签约通过填入APPID后开通」, 不假扣款假开通。私钥只放服务端。
- 支付宝开通步骤: ①支付宝开放平台(open.alipay.com)创建移动应用, 填 Android 包名与应用签名, 拿 APPID; ②开发设置配置接口加签方式(生成应用公私钥, 公钥上传开放平台, 私钥只存服务端)与应用网关(服务端异步回调地址); ③应用提交审核上线; ④商家平台产品中心签约「App支付」, 材料一般含已上架应用名称/应用市场(未上架需 Demo 或产品说明文档)、经营内容与价格信息须与营业执照经营范围一致、开发者与支付宝账号名称不一致需授权函; ⑤签约通过后填入 APPID 与服务端下单接口并接支付宝 SDK 调起, 服务端回调验真后开通会员。费率 0.6%-1.0%(一般行业 0.6%、特殊行业 1.0%), 以签约页为准; 默认结算到签约账号支付宝余额, 新签约商家可能次日结算, 以签约页为准。

## 发版清单（每版必做）

1. 先建 GitHub Release 传 `Aimely-vX.Y.Z.apk`，实测直链可下载，再更新 `version.json`（build +1，`downloadUrls` 写镜像直链）。
   国内免 VPN 更新链路：App 检查更新依次试 Supabase RPC `get_app_version` → gh-proxy.com 镜像 → jsDelivr(gcore/fastly/cdn) → gh.ddlc.top → raw 直连；APK 下载依次试 gh-proxy.com / gh.ddlc.top / gh-proxy.org 镜像 → 直连。发版后须在 Supabase 更新 `app_version` 表一行（见 `supabase/app_version.sql`），并 purge jsDelivr 缓存：https://purge.jsdelivr.net/gh/sunweidong772-blip/couple-space-clay@main/version.json
2. 同步产品主页 `docs/index.html`：下载链接、当前版本、更新日志新增本版完整条目（每版写全，不删旧版）。
3. 交付附已修复清单，未真机验证不称跑通。
