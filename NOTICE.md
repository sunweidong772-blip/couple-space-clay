# 开源来源与许可

本 App 的 UI 基于以下开源项目二次开发使用（以依赖库形式引入，未复制其源码）：

- **clay_ui**（粘土拟态设计系统，作者 wenkaifan0720，仓库 flutter_design_systems）
  - 许可：BSD 3-Clause License
  - 来源：https://pub.dev/packages/clay_ui
  - 内含 Rubik 字体（SIL Open Font License 1.1）、Lucide 图标（ISC / MIT）
- **Hux UI**（作者 lofidesigner / Zoe Gilbert）
  - 许可：MIT License
  - 来源：https://github.com/lofidesigner/hux ，https://pub.dev/packages/hux
- **ui_core**（clay_ui 的基础库，作者 wenkaifan0720）
  - 来源：https://pub.dev/packages/ui_core
- **lucide_icons_flutter**：MIT License
- **shared_preferences**：BSD 3-Clause License（Flutter 官方插件）

各库的完整许可文本随 pub 依赖一同分发，可在 App 内「我的 → 关于与开源许可」查看 Flutter 自动汇总的许可页。
- **video_player**（Flutter 官方插件，BSD 3-Clause）：一起看片视频播放
- **web_socket_channel**（BSD 3-Clause）：一起看片同步通道
- 一起看片同步走 EMQX 公开 MQTT 服务器 broker.emqx.io（公共服务，房间码即频道）；
  预置片子为 Blender Foundation 开源电影（CC-BY）直链。

## v1.2 全局手绘贴纸风
- 全局 UI 已换为自绘手绘贴纸风（lib/sticker.dart，CustomPainter 粗描边贴纸图标），不再依赖 clay_ui / Hux / ui_core / lucide。
- 字体：站酷快乐体 ZCOOL KuaiLe，SIL Open Font License 1.1，许可文本见 assets/fonts/ZCOOLKuaiLe-OFL.txt，来源 https://github.com/googlefonts/zcool-kuaile
- 一起看片真同步：同房间码经 EMQX 公开 MQTT (broker.emqx.io, WSS) 同步播放/暂停/进度/换片/弹幕聊天；视频为 mp4/m3u8 直链，预置 Blender 开源电影 (CC-BY)。
