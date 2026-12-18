// Aimely客服（微信对话开放平台智能客服）接入准备
// 机器人建好后，把应用绑定→网页 H5 代码里的 appId 填到 aimelyCsAppId，
// 入口即通；未填时入口显示「客服即将开通」并引导官方群，不是假按钮。
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'sticker.dart';

/// Aimely客服机器人在对话平台的应用 appId（网页 H5 接入代码里的 appId）。
/// 东东 2026-12-18 提供 Aimely客服网页代码后填入。
const aimelyCsAppId = 'kC10DLdpKRRtSg8qKsCS8qa10dmo1D';

const aimelyCsRobotName = 'Aimely客服';
const aimelyOfficialGroup = '1109731425';
const aimelyCsEmail = '2991792152@qq.com';

bool get aimelyCsReady => aimelyCsAppId.isNotEmpty;

/// 每台设备一个稳定的访客标识，避免所有用户共用同一会话串话。
Future<String> _visitorId() async {
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString('cs_visitor_id');
  if (id == null || id.isEmpty) {
    final r = Random();
    id = 'aimely-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
        '-${r.nextInt(1 << 30).toRadixString(36)}';
    await prefs.setString('cs_visitor_id', id);
  }
  return id;
}

/// 客服承载页：App WebView 无域名，直接加载对话平台会被可信域名
/// 白名单拦截（真机 v1.5.29 报「当前页面域名未在可信域名白名单中」）。
/// 改为加载已加白名单的 github.io 域名下 cs.html，由它内嵌全屏会话。
Uri _sessionUri(String visitorId) => Uri.https(
      'sunweidong772-blip.github.io',
      '/couple-space-clay/cs.html',
      {'openid': visitorId},
    );

class CustomerServicePage extends StatefulWidget {
  const CustomerServicePage({super.key});

  @override
  State<CustomerServicePage> createState() => _CustomerServicePageState();
}

class _CustomerServicePageState extends State<CustomerServicePage> {
  WebViewController? _controller;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (aimelyCsReady) _initWebView();
  }

  Future<void> _initWebView() async {
    final visitorId = await _visitorId();
    if (!mounted) return;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFF6F8))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame == true && mounted) {
            setState(() {
              _loading = false;
              _failed = true;
            });
          }
        },
      ))
      ..loadRequest(_sessionUri(visitorId));
    setState(() => _controller = controller);
  }

  Future<void> _openGroup() async {
    final ok = await launchUrl(
      Uri.parse(
          'mqqapi://card/show_pslcard?src_type=internal&version=1&uin=$aimelyOfficialGroup&card_type=group&source=qrcode'),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      await Clipboard.setData(const ClipboardData(text: aimelyOfficialGroup));
      if (mounted) _toast('没拉起 QQ，官方群号 $aimelyOfficialGroup 已复制');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      backgroundColor: cuteInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      duration: const Duration(seconds: 2),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF6F8),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: cuteInk,
        leading: GestureDetector(
          onTap: () => Navigator.of(context).maybePop(),
          child: const Center(
            child: RotatedBox(
              quarterTurns: 2,
              child: StickerIcon('chevron', size: 30, bare: true),
            ),
          ),
        ),
        title: const Row(
          children: [
            Text('联系客服',
                style: TextStyle(
                    fontFamily: 'ZCOOLKuaiLe',
                    fontWeight: FontWeight.w900, fontSize: 21, color: cuteInk)),
            SizedBox(width: 7),
            StickerIcon('chat', size: 26, bare: true),
          ],
        ),
      ),
      body: aimelyCsReady ? _chatBody() : _comingSoonBody(),
    );
  }

  Widget _chatBody() {
    if (_failed) {
      return _noticeBody(
        title: '客服没打开呀',
        body: '网络好像不太给力，检查一下再试。急事可以进官方 QQ 群 $aimelyOfficialGroup，'
            '或发客服邮箱 $aimelyCsEmail，我们陪你看。',
        retry: true,
      );
    }
    return Stack(
      children: [
        if (_controller != null) WebViewWidget(controller: _controller!),
        if (_loading)
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                StickerIcon('chat', size: 64),
                SizedBox(height: 14),
                Text('叮咚，正在转接 Aimely 小客服…',
                    style: TextStyle(
                        fontFamily: 'ZCOOLKuaiLe',
                        color: cuteSub, fontSize: 14, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _comingSoonBody() => _noticeBody(
        title: '客服即将开通',
        body: 'Aimely 小客服正在准备中，很快就能在这里陪你聊天啦。'
            '现在有问题先去官方 QQ 群 $aimelyOfficialGroup，'
            '或发客服邮箱 $aimelyCsEmail，别慌，咱们一步一步来。',
      );

  Widget _noticeBody(
      {required String title, required String body, bool retry = false}) {
    return CuteBackground(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              CuteCard(
                color: cutePinkSoft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        StickerIcon('support', size: 52),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text('嗨，我是 Aimely 小客服',
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: cuteInk)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(title,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: cuteInk)),
                    const SizedBox(height: 6),
                    Text(body,
                        style: const TextStyle(
                            color: cuteSub, fontSize: 13, height: 1.6)),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (retry)
                CuteButton(
                  onPressed: () {
                    setState(() {
                      _failed = false;
                      _loading = true;
                      _controller = null;
                    });
                    _initWebView();
                  },
                  child: const Text('再试一次'),
                ),
              if (retry) const SizedBox(height: 10),
              CuteButton(
                onPressed: _openGroup,
                child: const Text('进官方 QQ 群 $aimelyOfficialGroup'),
              ),
              const SizedBox(height: 10),
              CuteButton(
                onPressed: () async {
                  await Clipboard.setData(
                      const ClipboardData(text: aimelyCsEmail));
                  if (mounted) _toast('客服邮箱已复制');
                },
                child: const Text('复制客服邮箱 $aimelyCsEmail'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
