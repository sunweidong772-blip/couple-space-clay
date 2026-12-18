// Aimely 原生客服页（奶油粉贴纸风，站酷快乐体）
// 问答走 Supabase Edge Function aimely-cs 代理微信对话开放平台开放 API，
// 密钥只在服务端。转人工打开已通的承载页进客服面板。
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'sticker.dart';

const aimelyCsAppId = 'kC10DLdpKRRtSg8qKsCS8qa10dmo1D';
const aimelyCsReady = true;
const aimelyOfficialGroup = '1109731425';
const _csApi =
    'https://jduouhfpbcocthcgrvhd.supabase.co/functions/v1/aimely-cs/query';
const _anonKey = 'sb_publishable_8Bfuno5NA5yiZwVbQBU6Hw_3uJ10yg6';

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

class _Msg {
  _Msg(this.text, this.mine);
  final String text;
  final bool mine;
}

class CustomerServicePage extends StatefulWidget {
  const CustomerServicePage({super.key});
  @override
  State<CustomerServicePage> createState() => _State();
}

class _State extends State<CustomerServicePage> {
  final _msgs = <_Msg>[
    _Msg('嗨，我是 Aimely 客服小me，陪你把每一天都过成纪念日。绑定、打卡、会员、定位，哪里卡住都可以问我，回复转人工就能找到真人哦。', false),
  ];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  List<String> _options = ['会员怎么开通', '怎么绑定呀', '消息没互通', '权限怎么获取', '转人工'];

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  bool _isHuman(String q) =>
      q == '人工' || q.contains('转人工') || q.contains('人工客服') || q.contains('真人客服');

  Future<void> _send(String raw) async {
    final q = raw.trim();
    if (q.isEmpty || _sending) return;
    if (_isHuman(q)) {
      _input.clear();
      setState(() => _msgs.add(_Msg(q, true)));
      _toBottom();
      // 开放API会话(channel 2)不进客服面板,人工接待走H5渠道(channel 7)
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) _human();
      return;
    }
    _input.clear();
    setState(() {
      _msgs.add(_Msg(q, true));
      _sending = true;
    });
    _toBottom();
    try {
      final uid = await _visitorId();
      final r = await http
          .post(Uri.parse(_csApi),
              headers: {
                'Content-Type': 'application/json',
                'apikey': _anonKey,
                'Authorization': 'Bearer $_anonKey',
              },
              body: jsonEncode({'query': q, 'userid': uid}))
          .timeout(const Duration(seconds: 20));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (d['ok'] == true && d['needHuman'] == true) {
        setState(() => _msgs.add(_Msg('好呀，正在带你去找真人小伙伴…', false)));
        _toBottom();
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (mounted) _human();
        return;
      }
      if (d['ok'] == true) {
        final opts = (d['options'] as List?)?.cast<String>() ?? [];
        setState(() {
          _msgs.add(_Msg('${d['answer']}', false));
          if (opts.isNotEmpty) _options = opts;
        });
      } else {
        setState(() => _msgs.add(_Msg(
            '小me暂时没接上，点右上角转人工，或者进官方 QQ 群 $aimelyOfficialGroup 找真人哦',
            false)));
      }
    } catch (_) {
      setState(() => _msgs.add(_Msg(
          '网络好像卡住啦，稍后再试，或者点转人工找真人小伙伴哦', false)));
    } finally {
      if (mounted) setState(() => _sending = false);
      _toBottom();
    }
  }

  void _human() {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const _HumanPage()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CuteBackground(
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: const Icon(Icons.chevron_left,
                      size: 34, color: cutePink),
                ),
                const Text('联系客服',
                    style: TextStyle(
                        fontFamily: 'ZCOOLKuaiLe',
                        fontSize: 24,
                        color: cuteInk)),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                      color: cuteBlueSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: cuteInk, width: 2)),
                  child: const Icon(Icons.favorite,
                      size: 16, color: cutePink),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: _human,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 9),
                    decoration: BoxDecoration(
                        color: cutePink,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: cuteInk, width: 2.2)),
                    child: const Text('转人工',
                        style: TextStyle(
                            fontFamily: 'ZCOOLKuaiLe',
                            fontSize: 17,
                            color: Colors.white)),
                  ),
                ),
              ]),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(18, 8, 18, 4),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: cuteInk, width: 2.2)),
              child: Row(children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: cuteInk, width: 2.2)),
                  child: ClipOval(
                      child: Image.asset('assets/cs_xiaome_avatar.png',
                          fit: BoxFit.cover)),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Aimely 客服小me',
                            style: TextStyle(
                                fontFamily: 'ZCOOLKuaiLe',
                                fontSize: 21,
                                color: cuteInk)),
                        Text('● 在线 · 秒回哦',
                            style: TextStyle(
                                fontFamily: 'ZCOOLKuaiLe',
                                fontSize: 14,
                                color: cuteSub)),
                        SizedBox(height: 4),
                        Text('陪你把每一天都过成纪念日',
                            style: TextStyle(
                                fontFamily: 'ZCOOLKuaiLe',
                                fontSize: 14,
                                color: cuteSub)),
                      ]),
                ),
              ]),
            ),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                itemCount: _msgs.length + (_sending ? 1 : 0),
                itemBuilder: (_, i) {
                  if (i == _msgs.length) {
                    return const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('叮咚，正在转接 Aimely 客服小me…',
                          style: TextStyle(
                              fontFamily: 'ZCOOLKuaiLe',
                              fontSize: 14,
                              color: cuteSub)),
                    );
                  }
                  final m = _msgs[i];
                  return Align(
                    alignment:
                        m.mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!m.mine) ...[
                          Container(
                            width: 38,
                            height: 38,
                            margin: const EdgeInsets.only(right: 8, top: 2),
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: cuteInk, width: 2)),
                            child: ClipOval(
                                child: Image.asset(
                                    'assets/cs_xiaome_avatar.png',
                                    fit: BoxFit.cover)),
                          ),
                        ],
                        Flexible(
                          child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.78),
                      decoration: BoxDecoration(
                          color: m.mine ? cutePink : Colors.white,
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(20),
                            topRight: const Radius.circular(20),
                            bottomLeft: Radius.circular(m.mine ? 20 : 4),
                            bottomRight: Radius.circular(m.mine ? 4 : 20),
                          ),
                          border: Border.all(color: cuteInk, width: 2.2),
                          boxShadow: const [
                            BoxShadow(
                                color: Color(0xFFFFC7D6),
                                offset: Offset(3, 3))
                          ]),
                      child: Text(m.text,
                          style: TextStyle(
                              fontFamily: 'ZCOOLKuaiLe',
                              fontSize: 17,
                              height: 1.45,
                              color: m.mine ? Colors.white : cuteInk)),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final o in _options)
                    GestureDetector(
                      onTap: () => _send(o),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                            color: cutePinkSoft,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: cuteInk, width: 2)),
                        child: Text(o,
                            style: const TextStyle(
                                fontFamily: 'ZCOOLKuaiLe',
                                fontSize: 16,
                                color: cutePink)),
                      ),
                    ),
                ]),
              ),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: cuteInk, width: 2.2)),
              child: Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                      color: cuteYellow,
                      shape: BoxShape.circle,
                      border: Border.all(color: cuteInk, width: 2)),
                  child: const Icon(Icons.add, color: cuteInk),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _input,
                    style: const TextStyle(
                        fontFamily: 'ZCOOLKuaiLe',
                        fontSize: 17,
                        color: cuteInk),
                    decoration: const InputDecoration(
                        hintText: '问问小me…',
                        hintStyle: TextStyle(
                            fontFamily: 'ZCOOLKuaiLe', color: cuteSub),
                        border: InputBorder.none),
                    onSubmitted: _send,
                  ),
                ),
                GestureDetector(
                  onTap: () => _send(_input.text),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 10),
                    decoration: BoxDecoration(
                        color: cutePink,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: cuteInk, width: 2)),
                    child: const Text('发送',
                        style: TextStyle(
                            fontFamily: 'ZCOOLKuaiLe',
                            fontSize: 17,
                            color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 转人工：打开已通的承载页会话，进对话平台客服面板。
class _HumanPage extends StatefulWidget {
  const _HumanPage();
  @override
  State<_HumanPage> createState() => _HumanState();
}

class _HumanState extends State<_HumanPage> {
  WebViewController? _c;
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final uid = await _visitorId();
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..loadRequest(Uri.https('sunweidong772-blip.github.io',
          '/couple-space-clay/cs.html', {'openid': uid, 'human': '1'}));
    if (mounted) setState(() => _c = c);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('转人工',
              style: TextStyle(fontFamily: 'ZCOOLKuaiLe')),
          backgroundColor: const Color(0xFFFFF6F8),
          foregroundColor: cuteInk,
          elevation: 0,
        ),
        body: Column(children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            color: const Color(0xFFFFE3EC),
            child: const Text('在下方发送「转人工」，真人小伙伴就能在客服面板看到你啦',
                style: TextStyle(
                    fontFamily: 'ZCOOLKuaiLe', fontSize: 16, color: cuteInk)),
          ),
          Expanded(
              child: _c == null
            ? const Center(
                child: Text('叮咚，正在转接 Aimely 客服小me…',
                    style: TextStyle(fontFamily: 'ZCOOLKuaiLe')))
            : WebViewWidget(controller: _c!)),
        ]),
      );
}
