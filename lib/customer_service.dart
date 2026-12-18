// Aimely 原生客服页（奶油粉贴纸风，站酷快乐体）
// 问答走 Supabase Edge Function aimely-cs 代理微信对话开放平台开放 API，
// 密钥只在服务端。转人工打开已通的承载页进客服面板。
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'sticker.dart';

const aimelyCsAppId = 'kC10DLdpKRRtSg8qKsCS8qa10dmo1D';
const aimelyCsReady = true;
const aimelyOfficialGroup = '1109731425';
const _csApi =
    'https://jduouhfpbcocthcgrvhd.supabase.co/functions/v1/aimely-cs/query';
const _anonKey = 'sb_publishable_8Bfuno5NA5yiZwVbQBU6Hw_3uJ10yg6';
const _supportApi =
    'https://jduouhfpbcocthcgrvhd.supabase.co/functions/v1/studio-support';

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
  bool _humanMode = false;
  bool _feishuReady = false;
  String? _sessionCode;
  String? _sessionSecret;
  int _lastMsgId = 0;
  Timer? _poll;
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
    if (_humanMode) {
      await _sendHuman(q);
      return;
    }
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

  Future<Map<String, dynamic>?> _supportPost(
      String path, Map<String, dynamic> body) async {
    try {
      final r = await http
          .post(Uri.parse('$_supportApi$path'),
              headers: {
                'Content-Type': 'application/json',
                'apikey': _anonKey,
                'Authorization': 'Bearer $_anonKey',
              },
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
      return jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _ensureSession() async {
    if (_sessionCode != null && _sessionSecret != null) return true;
    final prefs = await SharedPreferences.getInstance();
    _sessionCode = prefs.getString('cs_human_code');
    _sessionSecret = prefs.getString('cs_human_secret');
    _lastMsgId = prefs.getInt('cs_human_last_id') ?? 0;
    if (_sessionCode != null && _sessionSecret != null) return true;
    final d = await _supportPost(
        '/session', {'nickname': 'Aimely用户', 'contact': ''});
    if (d == null || d['ok'] != true) return false;
    _sessionCode = '${d['sessionCode']}';
    _sessionSecret = '${d['visitorSecret']}';
    _feishuReady = d['feishuConfigured'] == true;
    await prefs.setString('cs_human_code', _sessionCode!);
    await prefs.setString('cs_human_secret', _sessionSecret!);
    return true;
  }

  Future<void> _pollHuman() async {
    if (!_humanMode || _sessionCode == null) return;
    try {
      final uri = Uri.parse('$_supportApi/messages').replace(queryParameters: {
        'sessionCode': _sessionCode!,
        'visitorSecret': _sessionSecret!,
        'after': '$_lastMsgId',
      });
      final r = await http.get(uri, headers: {
        'apikey': _anonKey,
        'Authorization': 'Bearer $_anonKey',
      }).timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (d['ok'] != true) return;
      _feishuReady = d['feishuConfigured'] == true;
      final list = (d['messages'] as List?) ?? [];
      var changed = false;
      for (final m in list) {
        final id = (m['id'] as num?)?.toInt() ?? 0;
        if (id > _lastMsgId) _lastMsgId = id;
        if (m['sender'] == 'agent') {
          _msgs.add(_Msg('${m['content']}', false));
          changed = true;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('cs_human_last_id', _lastMsgId);
      if (changed && mounted) {
        setState(() {});
        _toBottom();
      }
    } catch (_) {}
  }

  Future<void> _sendHuman(String q) async {
    _input.clear();
    setState(() {
      _msgs.add(_Msg(q, true));
      _sending = true;
    });
    _toBottom();
    final ok = await _ensureSession();
    Map<String, dynamic>? d;
    if (ok) {
      d = await _supportPost('/message', {
        'sessionCode': _sessionCode,
        'visitorSecret': _sessionSecret,
        'content': q,
      });
      // 会话失效(服务端清理)则重建再发一次
      if (d == null || d['ok'] != true) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('cs_human_code');
        await prefs.remove('cs_human_secret');
        _sessionCode = null;
        _sessionSecret = null;
        _lastMsgId = 0;
        if (await _ensureSession()) {
          d = await _supportPost('/message', {
            'sessionCode': _sessionCode,
            'visitorSecret': _sessionSecret,
            'content': q,
          });
        }
      }
    }
    if (mounted) {
      setState(() {
        _sending = false;
        if (d == null || d['ok'] != true) {
          _msgs.add(_Msg(
              '消息没发出去，检查网络再试，或者进官方 QQ 群 $aimelyOfficialGroup 找真人哦',
              false));
        } else {
          _feishuReady = d['feishuConfigured'] == true;
        }
      });
      _toBottom();
    }
    _pollHuman();
  }

  void _human() {
    if (_humanMode) return;
    setState(() {
      _humanMode = true;
      _options = [];
      _msgs.add(_Msg('好呀，已经帮你转到真人小伙伴啦。直接在下面打字发消息，真人回复会回到这里哦。', false));
    });
    _toBottom();
    _ensureSession().then((ok) {
      if (!mounted) return;
      if (!ok) {
        setState(() => _msgs.add(_Msg(
            '真人通道暂时没接上，留言会先保存；急事进官方 QQ 群 $aimelyOfficialGroup 哦',
            false)));
      } else if (!_feishuReady) {
        setState(() => _msgs.add(_Msg(
            '真人通道开通中，你的留言会保存下来，看到后就在这里回复你哦', false)));
      }
      _toBottom();
      _pollHuman();
    });
    _poll?.cancel();
    _poll = Timer.periodic(
        const Duration(seconds: 4), (_) => _pollHuman());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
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
                    child: Text(_humanMode ? '真人接待中' : '转人工',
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
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _input,
                    style: const TextStyle(
                        fontFamily: 'ZCOOLKuaiLe',
                        fontSize: 17,
                        color: cuteInk),
                    decoration: InputDecoration(
                        hintText: _humanMode ? '给真人小伙伴留言…' : '问问小me…',
                        hintStyle: const TextStyle(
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
