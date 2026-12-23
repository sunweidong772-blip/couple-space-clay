// Aimely 原生客服页（奶油粉贴纸风，站酷快乐体）
// 小me 问答走 aimely-cs；转人工走 studio-support 飞书通道:
// 真人接入换官方客服头像+等级并自动发欢迎语, 人工期间小me离线,
// 用户/客服都可结束对话, 结束后星级评分推送飞书客服群。
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'sticker.dart';

const aimelyCsAppId = 'kC10DLdpKRRtSg8qKsCS8qa10dmo1D';
const aimelyCsReady = true;
const aimelyOfficialGroup = '1109731425';
const _csApi =
    'https://jduouhfpbcocthcgrvhd.supabase.co/functions/v1/aimely-cs/query';
const _anonKey = 'sb_publishable_8Bfuno5NA5yiZwVbQBU6Hw_3uJ10yg6';
const _reviewInvite =
    '本次会话即将结束，能给您把问题解决好真的非常开心，方便的话麻烦给本次服务点亮五个小星星，您的鼓励就是我的最大动力。期待下次再见啦，拜拜～';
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

enum _Kind { bot, human, system, mine }

class _Msg {
  _Msg(this.text, this.kind, {this.id = 0, this.agentNo, this.agentRole, this.agentAvatar});
  final String text;
  final _Kind kind;
  final int id;
  // 发送时客服身份快照: 会话结束交回小me后历史消息头像名牌不变
  final String? agentNo;
  final String? agentRole;
  final String? agentAvatar; // 个人头像(data URL), 轮询到新版由 _avatarByNo 覆盖历史
  bool get mine => kind == _Kind.mine;
}

class CustomerServicePage extends StatefulWidget {
  const CustomerServicePage({super.key});
  @override
  State<CustomerServicePage> createState() => _State();
}

class _State extends State<CustomerServicePage> {
  final _msgs = <_Msg>[
    _Msg('嗨，我是 Aimely 客服小me，陪你把每一天都过成纪念日。绑定、打卡、会员、定位，哪里卡住都可以问我，回复转人工就能找到真人哦。',
        _Kind.bot),
  ];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _chipScroll = ScrollController();
  bool _chipsAtEnd = false;
  final _comment = TextEditingController();
  bool _sending = false;
  bool _humanMode = false; // 真人接待中
  bool _ratingMode = false; // 已结束, 待评分
  bool _feishuReady = false;
  String? _agentNo;
  String? _agentName;
  String? _agentRole;
  String? _agentAvatar;
  int _agentAvatarVersion = 0;
  // 工号->当前头像: 客服换头像后历史消息一起更新, 不看旧的
  final _avatarByNo = <String, String>{};
  final _avatarBytesCache = <String, Uint8List>{};
  int _stars = 5;
  String? _sessionCode;
  String? _sessionSecret;
  int _lastMsgId = 0;
  final _seenIds = <int>{};
  Timer? _poll;
  static const _defaultOptions = ['会员怎么开通', '怎么绑定呀', '消息没互通', '权限怎么获取', '查工单进度', '转人工'];
  List<String> _options = List.of(_defaultOptions);

  @override
  void initState() {
    super.initState();
    _chipScroll.addListener(() {
      if (!_chipScroll.hasClients) return;
      final atEnd = _chipScroll.position.pixels >=
          _chipScroll.position.maxScrollExtent - 4;
      if (atEnd != _chipsAtEnd && mounted) {
        setState(() => _chipsAtEnd = atEnd);
      }
    });
    _restoreHuman();
  }

  Future<void> _restoreHuman() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('cs_human_mode') != true) return;
    _sessionCode = prefs.getString('cs_human_code');
    _sessionSecret = prefs.getString('cs_human_secret');
    _lastMsgId = prefs.getInt('cs_human_last_id') ?? 0;
    _agentNo = prefs.getString('cs_agent_no');
    _agentRole = prefs.getString('cs_agent_role');
    if (_sessionCode == null || _sessionSecret == null || !mounted) return;
    setState(() {
      _humanMode = true;
      _options = [];
    });
    _startPoll();
    _pollHuman();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  // 微信客服：跳「小方块Aimely会员」小程序客服页，点官方客服按钮进
  // 小程序客服会话（微信对话开放平台机器人接管，可转人工）。
  // 客服会话只能在小程序内由用户点击唤起，外部 App 不能直达会话，
  // 所以这里是两步：App 拉起小程序客服页 -> 用户点按钮进会话。
  // 前提：小程序 1.1.3（含 pages/cs/cs）已发布，且 MP 后台明文 Scheme
  // 已声明 pages/cs/cs（与 pages/order/order 分号分隔）。
  Future<void> _openWechatCs() async {
    final query = Uri.encodeQueryComponent('from=app');
    final path = Uri.encodeQueryComponent('pages/cs/cs');
    final uri = Uri.parse(
        'weixin://dl/business/?appid=wxdeba6931130eaed3'
        '&path=$path&query=$query&env_version=release');
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched && mounted) {
      await Clipboard.setData(const ClipboardData(text: '小方块Aimely会员'));
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('微信客服'),
          content: const Text(
              '没能打开微信小程序。已复制「小方块Aimely会员」，请确认已安装微信，或在微信里搜索这个名字，打开后点「联系 Aimely 小客服」就能聊。'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('知道了')),
          ],
        ),
      );
    }
  }

  bool _isHuman(String q) =>
      q == '人工' || q.contains('转人工') || q.contains('人工客服') || q.contains('真人客服');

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
    final d = await _supportPost('/session', {'nickname': 'Aimely用户', 'contact': ''});
    if (d == null || d['ok'] != true) return false;
    _sessionCode = '${d['sessionCode']}';
    _sessionSecret = '${d['visitorSecret']}';
    _feishuReady = d['feishuConfigured'] == true;
    await prefs.setString('cs_human_code', _sessionCode!);
    await prefs.setString('cs_human_secret', _sessionSecret!);
    return true;
  }

  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _pollHuman());
  }

  Future<void> _pollHuman({bool force = false}) async {
    if ((!force && !_humanMode && !_ratingMode) || _sessionCode == null) return;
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
      var changed = false;
      // 转接/认领后等级变了: 头部头像+等级立刻刷新
      final newNo = (d['agentNo'] == null || '${d['agentNo']}' == 'null') ? null : '${d['agentNo']}';
      final newName = (d['agentName'] == null || '${d['agentName']}' == 'null') ? null : '${d['agentName']}';
      final newRole = (d['agentRole'] == null || '${d['agentRole']}' == 'null') ? null : '${d['agentRole']}';
      if (newNo != _agentNo) { _agentNo = newNo; changed = true; }
      if (newName != _agentName) { _agentName = newName; changed = true; }
      if (newRole != _agentRole) { _agentRole = newRole; changed = true; }
      final newAvatar = (d['agentAvatar'] == null || '${d['agentAvatar']}' == 'null') ? null : '${d['agentAvatar']}';
      final newAvatarVer = (d['agentAvatarVersion'] as num?)?.toInt() ?? 0;
      if (newAvatar != _agentAvatar || newAvatarVer != _agentAvatarVersion) {
        _agentAvatar = newAvatar; _agentAvatarVersion = newAvatarVer; changed = true;
      }
      final avatars = d['agentAvatars'];
      if (avatars is Map) {
        avatars.forEach((no, v) {
          if (v is Map && v['avatar'] != null && _avatarByNo['$no'] != '${v['avatar']}') {
            _avatarByNo['$no'] = '${v['avatar']}'; changed = true;
          }
        });
      }
      for (final m in (d['messages'] as List?) ?? []) {
        final id = (m['id'] as num?)?.toInt() ?? 0;
        if (id > _lastMsgId) _lastMsgId = id;
        if (id > 0 && !_seenIds.add(id)) continue; // 客户端再去重一层
        if (m['sender'] == 'agent') {
          _msgs.add(_Msg('${m['content']}', _Kind.human, id: id,
              agentNo: (m['agentNo'] == null || '${m['agentNo']}' == 'null')
                  ? _agentNo : '${m['agentNo']}',
              agentRole: (m['agentRole'] == null || '${m['agentRole']}' == 'null')
                  ? _agentRole : '${m['agentRole']}'));
          changed = true;
        } else if (m['sender'] == 'bot') {
          _msgs.add(_Msg('${m['content']}', _Kind.bot, id: id));
          changed = true;
        } else if (m['sender'] == 'system') {
          _msgs.add(_Msg('${m['content']}', _Kind.system, id: id));
          changed = true;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('cs_human_last_id', _lastMsgId);
      if (_agentNo != null) { await prefs.setString('cs_agent_no', _agentNo!); } else { await prefs.remove('cs_agent_no'); }
      if (_agentRole != null) { await prefs.setString('cs_agent_role', _agentRole!); } else { await prefs.remove('cs_agent_role'); }
      // 客服在飞书结束了对话 -> 交回小me前先评分
      if (d['humanStatus'] == 'closed' && _humanMode) {
        if (d['closedBy'] == 'service_hours') {
          // 非时段自动结束交回小me, 不评分
          setState(() { _humanMode = false; _ratingMode = false; _agentNo = null; _agentRole = null; });
        } else {
          _enterRating();
        }
        changed = true;
      }
      if (changed && mounted) {
        setState(() {});
        _toBottom();
      }
    } catch (_) {}
  }

  Future<void> _human() async {
    if (_humanMode) return;
    _msgs.add(_Msg('正在为您接通官方人工客服，请您耐心等待喔~', _Kind.bot));
    setState(() {
      _agentNo = null; _agentName = null; _agentRole = null;
      _humanMode = true;
      _ratingMode = false;
      _options = [];
      _sending = true;
    });
    _toBottom();
    final ok = await _ensureSession();
    Map<String, dynamic>? d;
    if (ok) {
      d = await _supportPost('/human/start', {
        'sessionCode': _sessionCode,
        'visitorSecret': _sessionSecret,
      });
    }
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cs_human_mode', d?['serviceHours'] != false);
    setState(() {
      _sending = false;
      if (d == null || d['ok'] != true) {
        _msgs.add(_Msg('真人通道暂时没接上，留言会先保存；急事进官方 QQ 群 $aimelyOfficialGroup 哦',
            _Kind.system));
      } else if (d['serviceHours'] == false) {
        // 非客服时段: 不进人工, 小me接待+正式版提醒, 可留言/工单
        _humanMode = false;
        _msgs.add(_Msg('${d['message'] ?? '您好，人工客服工作时间为每日 9:00–18:00，非工作时间由智能客服小me接待。您的留言与工单将在工作时间优先处理，感谢理解。'}', _Kind.system));
      } else {
        _agentNo = (d['agentNo'] == null || '${d['agentNo']}' == 'null') ? null : '${d['agentNo']}';
        _agentName = (d['agentName'] == null || '${d['agentName']}' == 'null') ? null : '${d['agentName']}';
        _agentRole = (d['agentRole'] == null || '${d['agentRole']}' == 'null') ? null : '${d['agentRole']}';
        _agentAvatar = (d['agentAvatar'] == null || '${d['agentAvatar']}' == 'null') ? null : '${d['agentAvatar']}';
        _agentAvatarVersion = (d['agentAvatarVersion'] as num?)?.toInt() ?? 0;
        if (_agentNo != null && _agentAvatar != null) _avatarByNo[_agentNo!] = _agentAvatar!;
        _feishuReady = d['feishuConfigured'] == true;
        if (!_feishuReady) {
          _msgs.add(_Msg('真人通道开通中，你的留言会保存下来，看到后就在这里回复你哦', _Kind.system));
        }
      }
    });
    if (_agentNo != null) { await prefs.setString('cs_agent_no', _agentNo!); } else { await prefs.remove('cs_agent_no'); }
    if (_agentRole != null) { await prefs.setString('cs_agent_role', _agentRole!); } else { await prefs.remove('cs_agent_role'); }
    _startPoll();
    _pollHuman(); // 欢迎语由服务端发, 拉回来显示
    _toBottom();
  }


  /// 提交工单: 投诉/退款/故障/账号/支付/其他, 后台与飞书同步处理
  Future<void> _submitTicket() async {
    var type = 'complaint';
    var contactType = 'wechat';
    final contactCtl = TextEditingController();
    final titleCtl = TextEditingController();
    final descCtl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('提交工单'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (v, label) in const [
                  ('complaint', '投诉'), ('refund', '退款'), ('bug', '故障'),
                  ('account', '账号'), ('payment', '支付'), ('other', '其他'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: type == v,
                    onSelected: (_) => setLocal(() => type = v),
                  ),
              ]),
              const SizedBox(height: 12),
              TextField(controller: titleCtl,
                  decoration: const InputDecoration(hintText: '标题，如：会员没到账')),
              const SizedBox(height: 10),
              TextField(controller: descCtl, maxLines: 4,
                  decoration: const InputDecoration(hintText: '详细说说发生了什么')),
              const SizedBox(height: 12),
              const Align(alignment: Alignment.centerLeft,
                  child: Text('联系方式（选一种，客服处理后联系你）')),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (v, label) in const [
                  ('qq', 'QQ'), ('phone', '电话'),
                  ('email', '邮箱'), ('wechat', '微信'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: contactType == v,
                    onSelected: (_) => setLocal(() => contactType = v),
                  ),
              ]),
              const SizedBox(height: 10),
              TextField(controller: contactCtl,
                  decoration: InputDecoration(hintText: switch (contactType) {
                    'qq' => '填你的 QQ 号',
                    'phone' => '填你的手机号',
                    'email' => '填你的邮箱',
                    _ => '填你的微信号',
                  })),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(ctx, true),
                child: const Text('提交工单')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (titleCtl.text.trim().isEmpty) {
      setState(() => _msgs.add(_Msg('工单标题不能为空哦', _Kind.system)));
      return;
    }
    if (contactCtl.text.trim().isEmpty) {
      setState(() => _msgs.add(_Msg('请填一种联系方式，客服处理后好联系你哦', _Kind.system)));
      return;
    }
    setState(() => _sending = true);
    await _ensureSession();
    final d = await _supportPost('/ticket', {
      'sessionCode': _sessionCode,
      'visitorSecret': _sessionSecret,
      'type': type,
      'title': titleCtl.text.trim(),
      'description': descCtl.text.trim(),
      'contactType': contactType,
      'contactValue': contactCtl.text.trim(),
    });
    if (!mounted) return;
    if (d != null && d['ok'] == true && d['ticketNo'] != null) {
      final prefs = await SharedPreferences.getInstance();
      final nos = prefs.getStringList('cs_my_tickets') ?? [];
      if (!nos.contains('${d['ticketNo']}')) nos.insert(0, '${d['ticketNo']}');
      await prefs.setStringList('cs_my_tickets', nos.take(20).toList());
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _msgs.add(_Msg(
          d != null && d['ok'] == true
              ? '工单已提交 · ${d['ticketNo']}，点下方「查工单进度」可看处理进度'
              : '工单提交失败，请稍后再试或转人工',
          _Kind.system));
    });
    _startPoll();
    await _pollHuman(force: true); // 拉小me工单提醒气泡(服务端 bot 消息)
    _toBottom();
  }

  /// 我的工单: 查自己提交工单的去向/状态/处理说明
  Future<void> _myTickets() async {
    await _ensureSession();
    final prefs = await SharedPreferences.getInstance();
    final nos = prefs.getStringList('cs_my_tickets') ?? [];
    List<dynamic> tickets = [];
    try {
      final uri = Uri.parse('$_supportApi/tickets').replace(queryParameters: {
        'sessionCode': _sessionCode ?? '',
        'visitorSecret': _sessionSecret ?? '',
        if (nos.isNotEmpty) 'nos': nos.join(','),
      });
      final r = await http.get(uri, headers: {
        'apikey': _anonKey, 'Authorization': 'Bearer $_anonKey',
      }).timeout(const Duration(seconds: 15));
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      tickets = (d['tickets'] as List?) ?? [];
    } catch (_) {}
    if (!mounted) return;
    const statusLabel = {
      'open': '待处理', 'processing': '处理中',
      'resolved': '已解决', 'closed': '已关闭',
    };
    const typeLabel = {
      'complaint': '投诉', 'refund': '退款', 'bug': '故障',
      'account': '账号', 'payment': '支付', 'other': '其他',
    };
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('我的工单'),
        content: SizedBox(
          width: double.maxFinite,
          child: tickets.isEmpty
              ? const Text('还没有工单。点「提交工单」把问题发给客服，处理进度会在这里显示。')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: tickets.length,
                  separatorBuilder: (_, _) => const Divider(height: 18),
                  itemBuilder: (_, i) {
                    final t = tickets[i] as Map<String, dynamic>;
                    final res = '${t['resolution'] ?? ''}'.trim();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${t['ticket_no']} · ${typeLabel[t['type']] ?? t['type']} · ${statusLabel[t['status']] ?? t['status']}',
                            style: const TextStyle(fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Text('${t['title'] ?? ''}'),
                        if (res.isNotEmpty && res != 'null') ...[
                          const SizedBox(height: 4),
                          Text('处理说明：$res'),
                        ],
                        const SizedBox(height: 4),
                        Text('提交 ${(t['created_at'] ?? '').toString().substring(0, 16).replaceAll('T', ' ')} · 更新 ${(t['updated_at'] ?? '').toString().substring(0, 16).replaceAll('T', ' ')}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    );
                  },
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
        ],
      ),
    );
  }

  void _enterRating() {
    _humanMode = false;
    _ratingMode = true;
    _stars = 5;
  }

  Future<void> _endHuman() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('结束人工对话？'),
        content: const Text('结束后会交回客服小me，并邀请你为本次服务评分。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('继续聊')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('结束对话')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _sending = true);
    // 服务端失败/超时也必须能结束: 本地先交回评分, 不卡在人工模式
    final d = await _supportPost('/human/end', {
      'sessionCode': _sessionCode,
      'visitorSecret': _sessionSecret,
    }).timeout(const Duration(seconds: 8), onTimeout: () => null);
    if (!mounted) return;
    setState(() {
      _sending = false;
      // 服务端成功时邀好评由服务端发(轮询拉回); 失败本地补发, 不重复
      if (d == null || d['ok'] != true) {
        _msgs.add(_Msg(_reviewInvite, _Kind.human, agentNo: _agentNo, agentRole: _agentRole));
      }
      _enterRating();
    });
    _pollHuman();
    _toBottom();
  }

  Future<void> _submitRating({bool skip = false}) async {
    setState(() => _sending = true);
    await _supportPost('/rating', {
      'sessionCode': _sessionCode,
      'visitorSecret': _sessionSecret,
      if (skip) 'skip': true,
      if (!skip) 'score': _stars,
      if (!skip) 'comment': _comment.text.trim(),
    });
    // 交回小me: 清人工会话, 下次转人工是新会话
    _poll?.cancel();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('cs_human_code');
    await prefs.remove('cs_human_secret');
    await prefs.remove('cs_human_last_id');
    await prefs.remove('cs_agent_no');
    await prefs.remove('cs_agent_role');
    await prefs.setBool('cs_human_mode', false);
    _sessionCode = null;
    _sessionSecret = null;
    _lastMsgId = 0;
    _seenIds.clear();
    _agentNo = null;
    _agentName = null;
    _agentRole = null;
    _comment.clear();
    if (!mounted) return;
    setState(() {
      _sending = false;
      _ratingMode = false;
      _humanMode = false;
      _options = List.of(_defaultOptions);
      _msgs.add(_Msg(
          skip ? '好啦，已经交回小me啦，还有什么可以帮你的吗？' : '谢谢你的评价，已经交回小me啦，还有什么可以帮你的吗？',
          _Kind.bot));
    });
    _toBottom();
  }

  Future<void> _sendHuman(String q) async {
    _input.clear();
    setState(() {
      _msgs.add(_Msg(q, _Kind.mine));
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
    }
    if (mounted) {
      setState(() {
        _sending = false;
        if (d != null && d['closed'] == true) {
          _enterRating();
        } else if (d == null || d['ok'] != true) {
          _msgs.add(_Msg('消息没发出去，检查网络再试，或者进官方 QQ 群 $aimelyOfficialGroup 找真人哦',
              _Kind.system));
        } else {
          _feishuReady = d['feishuConfigured'] == true;
        }
      });
      _toBottom();
    }
    _pollHuman();
  }

  Future<void> _send(String raw) async {
    final q = raw.trim();
    if (q.isEmpty || _sending) return;
    if (_humanMode) {
      await _sendHuman(q);
      return;
    }
    if (_ratingMode) return;
    if (q == '查工单进度' || q == '我的工单') {
      _input.clear();
      await _myTickets();
      return;
    }
    if (_isHuman(q)) {
      _input.clear();
      setState(() => _msgs.add(_Msg(q, _Kind.mine)));
      _toBottom();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) _human();
      return;
    }
    _input.clear();
    setState(() {
      _msgs.add(_Msg(q, _Kind.mine));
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
        // 转人工提示由 _human 统一发
        _toBottom();
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (mounted) _human();
        return;
      }
      if (d['ok'] == true) {
        final opts = (d['options'] as List?)?.cast<String>() ?? [];
        setState(() {
          _msgs.add(_Msg('${d['answer']}', _Kind.bot));
          if (opts.isNotEmpty) {
          // 快捷栏固定六个: 服务端给的在前, 缺的用默认补齐, 转人工放最后
          final merged = <String>[...opts];
          for (final o in _defaultOptions) {
            if (merged.length >= 6) break;
            if (!merged.contains(o)) merged.insert(merged.length - (merged.contains('转人工') ? 1 : 0), o);
          }
          _options = merged.take(6).toList();
        }
        });
      } else {
        setState(() => _msgs.add(_Msg(
            '小me暂时没接上，点右上角转人工，或者进官方 QQ 群 $aimelyOfficialGroup 找真人哦',
            _Kind.bot)));
      }
    } catch (_) {
      setState(() => _msgs.add(_Msg('网络好像卡住啦，稍后再试，或者点转人工找真人小伙伴哦', _Kind.bot)));
    } finally {
      if (mounted) setState(() => _sending = false);
      _toBottom();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _comment.dispose();
    _scroll.dispose();
    _chipScroll.dispose();
    super.dispose();
  }

  // 七级专属头像: 见习粉/专员薄荷/高级专员蓝星/主管紫/首席玫瑰翅膀/总监藏蓝金/创始人金耳机奶油西装
  String _roleKeyOf(String? role) => role == 'gm' ? 'founder' : role == 'senior' ? 'senior_specialist' : (role ?? 'agent');
  String get _roleKey => _roleKeyOf(_agentRole);
  String _roleLabelOf(String? role) => const {
        'founder': '创始人',
        'director': '总监',
        'chief': '首席客服',
        'supervisor': '主管',
        'senior_specialist': '高级专员',
        'specialist': '客服专员',
        'agent': '见习客服',
      }[_roleKeyOf(role)] ??
      '见习客服';
  String get _roleLabel => _roleLabelOf(_agentRole);
  String _humanAvatarOf(String? role) => const {
        'founder': 'assets/cs_avatar_founder_v4.png',
        'director': 'assets/cs_avatar_director_v4.png',
        'chief': 'assets/cs_avatar_chief_v4.png',
        'supervisor': 'assets/cs_avatar_supervisor_v4.png',
        'senior_specialist': 'assets/cs_avatar_senior_specialist_v4.png',
        'specialist': 'assets/cs_avatar_specialist_v4.png',
        'agent': 'assets/cs_avatar_agent_v4.png',
      }[_roleKeyOf(role)] ??
      'assets/cs_avatar_agent_v4.png';
  String get _humanAvatar => _humanAvatarOf(_agentRole);

  Uint8List? _avatarBytes(String? dataUrl) {
    if (dataUrl == null || !dataUrl.startsWith('data:')) return null;
    final cached = _avatarBytesCache[dataUrl];
    if (cached != null) return cached;
    try {
      final bytes = base64Decode(dataUrl.substring(dataUrl.indexOf(',') + 1));
      if (_avatarBytesCache.length > 20) _avatarBytesCache.clear();
      _avatarBytesCache[dataUrl] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _avatar(_Kind kind, double size, {String? role, String? avatar, String? agentNo}) {
    // 个人头像优先(客服自己上传/管理后台更换), 没有才等级默认图; 历史消息按工号取当前头像
    final custom = kind == _Kind.human
        ? (agentNo != null ? _avatarByNo[agentNo] : null) ?? avatar
        : null;
    final bytes = _avatarBytes(custom);
    // 手绘贴纸框: 最外圈白色描边 + 深色粗描边(东东确认手绘风); 自传头像同样套框
    return Transform.rotate(
      angle: kind == _Kind.human ? -0.02 : 0,
      child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          border: Border.all(color: Colors.white, width: size * 0.08),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))]),
      child: Container(
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: const Color(0xFF4A2C2A),
                width: kind == _Kind.human ? size * 0.055 : 2)),
        child: ClipOval(
          child: Container(
              color: Colors.white,
              child: bytes != null
                  ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
                  : Image.asset(
                      kind == _Kind.human
                          ? _humanAvatarOf(role)
                          : 'assets/cs_xiaome_avatar.png',
                      fit: BoxFit.cover)))),
      ),
    );
  }

  // 等级名牌: 手绘风胶囊(粗深色描边+白色外框+微倾斜, 东东确认); 自传头像后名牌不变
  Color _plateColorOf(String? role) => const {
        'founder': Color(0xFFE8A812),
        'director': Color(0xFF1E3A5F),
        'chief': Color(0xFFFB7185),
        'supervisor': Color(0xFFA78BFA),
        'senior_specialist': Color(0xFF38BDF8),
        'specialist': Color(0xFF34D399),
        'agent': Color(0xFFF472B6),
      }[_roleKeyOf(role)] ??
      cutePink;

  Widget _avatarWithPlate(_Kind kind, double size,
      {String? role, String? avatar, String? agentNo}) {
    final showPlate = kind == _Kind.human;
    if (!showPlate) return _avatar(kind, size, role: role);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _avatar(kind, size, role: role, avatar: avatar, agentNo: agentNo),
      const SizedBox(height: 4),
      Transform.rotate(
        angle: -0.025,
        child: Container(
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))],
              borderRadius: const BorderRadius.only(
                  topLeft: Radius.elliptical(999, 22),
                  topRight: Radius.elliptical(999, 18),
                  bottomLeft: Radius.elliptical(999, 18),
                  bottomRight: Radius.elliptical(999, 22))),
          child: Container(
            padding: EdgeInsets.symmetric(
                horizontal: size >= 50 ? 12 : 9, vertical: size >= 50 ? 3 : 2),
            decoration: BoxDecoration(
                color: _plateColorOf(role),
                border: Border.all(color: const Color(0xFF4A2C2A), width: 2.2),
                borderRadius: const BorderRadius.only(
                    topLeft: Radius.elliptical(999, 20),
                    topRight: Radius.elliptical(999, 16),
                    bottomLeft: Radius.elliptical(999, 16),
                    bottomRight: Radius.elliptical(999, 20))),
            child: Text(_roleLabelOf(role),
                style: TextStyle(
                    fontFamily: 'ZCOOLKuaiLe',
                    fontSize: size >= 50 ? 12.5 : 10.5,
                    height: 1.15,
                    color: Colors.white)),
          ),
        ),
      ),
    ]);
  }

  Widget _statusDot(bool online) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: online ? const Color(0xFF2ECC71) : const Color(0xFFB9B9B9),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final human = _humanMode;
    return Scaffold(
      body: CuteBackground(
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 14, 6),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Icon(Icons.chevron_left, size: 32, color: cutePink),
                ),
                Text('联系客服',
                    style: TextStyle(
                        fontFamily: 'ZCOOLKuaiLe', fontSize: 22, color: cuteInk)),
                const Spacer(),
                GestureDetector(
                  onTap: _submitTicket,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 8),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: cuteInk, width: 2.2)),
                    child: Text('提交工单', maxLines: 1, softWrap: false,
                        style: TextStyle(
                            fontFamily: 'ZCOOLKuaiLe',
                            fontSize: 15,
                            color: cutePink)),
                  ),
                ),
                const SizedBox(width: 8),
                if (!_ratingMode)
                  GestureDetector(
                    onTap: human ? _endHuman : _human,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 13, vertical: 8),
                      decoration: BoxDecoration(
                          color: human ? Colors.white : cutePink,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: cuteInk, width: 2.2)),
                      child: Text(human ? '结束对话' : '转人工', maxLines: 1, softWrap: false,
                          style: TextStyle(
                              fontFamily: 'ZCOOLKuaiLe',
                              fontSize: 15,
                              color: human ? cutePink : Colors.white)),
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
                _avatarWithPlate(human && _agentNo != null ? _Kind.human : _Kind.bot, 54, role: _agentRole, avatar: _agentAvatar, agentNo: _agentNo),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            human ? 'Aimely 官方客服' : 'Aimely 客服小me',
                            maxLines: 1, softWrap: false,
                            style: TextStyle(
                                fontFamily: 'ZCOOLKuaiLe',
                                fontSize: 20,
                                color: cuteInk)),
                        ),
                        Row(children: [
                          _statusDot(true),
                          const SizedBox(width: 6),
                          Flexible(child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(human ? (_agentNo == null ? '等待客服接入中' : '$_roleLabel·正在为您服务') : '在线 · 智能接待中', maxLines: 1, softWrap: false,
                                style: TextStyle(
                                    fontFamily: 'ZCOOLKuaiLe',
                                    fontSize: 14,
                                    color: const Color(0xFF1E9E57))),
                          )),
                        ]),
                        const SizedBox(height: 4),
                        Row(children: [
                          _statusDot(!human),
                          const SizedBox(width: 6),
                          Expanded(child: Text(
                              human
                                  ? '客服小me 已离线 · 结束对话后回来'
                                  : '陪你把每一天都过成纪念日',
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontFamily: 'ZCOOLKuaiLe',
                                  fontSize: 13,
                                  color: cuteSub))),
                        ]),
                      ]),
                ),
              ]),
            ),
            GestureDetector(
              onTap: _openWechatCs,
              child: Container(
                margin: const EdgeInsets.fromLTRB(18, 6, 18, 2),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: BoxDecoration(
                    color: cutePinkSoft,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: cuteInk, width: 2.2)),
                child: Row(children: [
                  Icon(Icons.chat_bubble_outline, size: 19, color: cutePink),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('微信客服 · 在微信里聊，回复不怕错过',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: 'ZCOOLKuaiLe',
                            fontSize: 15,
                            color: cuteInk)),
                  ),
                  Icon(Icons.chevron_right, size: 20, color: cuteSub),
                ]),
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                itemCount: _msgs.length + (_sending ? 1 : 0),
                itemBuilder: (_, i) {
                  if (i == _msgs.length) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                          human ? '叮咚，正在转接 Aimely 官方客服…' : '叮咚，正在转接 Aimely 客服小me…',
                          style: TextStyle(
                              fontFamily: 'ZCOOLKuaiLe',
                              fontSize: 14,
                              color: cuteSub)),
                    );
                  }
                  final m = _msgs[i];
                  if (m.kind == _Kind.system) {
                    return Center(
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                            color: cutePinkSoft,
                            borderRadius: BorderRadius.circular(999)),
                        child: Text(m.text,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontFamily: 'ZCOOLKuaiLe',
                                fontSize: 13,
                                color: cuteSub)),
                      ),
                    );
                  }
                  return Align(
                    alignment:
                        m.mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!m.mine) ...[
                          Padding(
                            padding: const EdgeInsets.only(right: 8, top: 2),
                            child: _avatarWithPlate(m.kind, 38, role: m.agentRole, avatar: m.agentAvatar, agentNo: m.agentNo),
                          ),
                        ],
                        Flexible(
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.of(context).size.width * 0.78),
                            decoration: BoxDecoration(
                                color: m.mine ? cutePink : Colors.white,
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(20),
                                  topRight: const Radius.circular(20),
                                  bottomLeft: Radius.circular(m.mine ? 20 : 4),
                                  bottomRight:
                                      Radius.circular(m.mine ? 4 : 20),
                                ),
                                border:
                                    Border.all(color: cuteInk, width: 2.2),
                                boxShadow: [
                                  BoxShadow(
                                      color: cutePinkSoft,
                                      offset: const Offset(3, 3))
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
            if (_ratingMode)
              Container(
                margin: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: cuteInk, width: 2.2)),
                child: Column(children: [
                  Text('为本次人工服务打个分吧',
                      style: TextStyle(
                          fontFamily: 'ZCOOLKuaiLe',
                          fontSize: 18,
                          color: cuteInk)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var n = 1; n <= 5; n++)
                        GestureDetector(
                          onTap: () => setState(() => _stars = n),
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey('star-$n-$_stars'),
                            tween: Tween(begin: 0, end: 1),
                            duration: Duration(milliseconds: 420 + n * 70),
                            curve: Curves.elasticOut,
                            builder: (_, t, child) => Transform.rotate(
                              angle: (1 - t) * (n.isOdd ? -0.35 : 0.35),
                              child: Transform.scale(
                                  scale: 0.55 + 0.45 * t, child: child),
                            ),
                            child: SizedBox(
                              width: 52,
                              height: 52,
                              child: CustomPaint(
                                  painter: _StickerStarPainter(
                                      lit: n <= _stars)),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _comment,
                    maxLength: 100,
                    style: TextStyle(
                        fontFamily: 'ZCOOLKuaiLe', fontSize: 15, color: cuteInk),
                    decoration: InputDecoration(
                      hintText: '想对客服说的话（可选）',
                      hintStyle: TextStyle(
                          fontFamily: 'ZCOOLKuaiLe', color: cuteSub),
                      counterText: '',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: _sending ? null : () => _submitRating(skip: true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: cuteInk, width: 2)),
                          child: Text('跳过',
                              style: TextStyle(
                                  fontFamily: 'ZCOOLKuaiLe',
                                  fontSize: 16,
                                  color: cuteSub)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: GestureDetector(
                        onTap: _sending ? null : () => _submitRating(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              color: cutePink,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: cuteInk, width: 2)),
                          child: const Text('提交评价',
                              style: TextStyle(
                                  fontFamily: 'ZCOOLKuaiLe',
                                  fontSize: 16,
                                  color: Colors.white)),
                        ),
                      ),
                    ),
                  ]),
                ]),
              )
            else ...[
              // 快捷问题横铺一行, 左右滑动; 右端露出下一颗+箭头提示可滑
              SizedBox(
                height: 44,
                child: Stack(children: [
                  ListView.separated(
                    controller: _chipScroll,
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(18, 2, 34, 6),
                    itemCount: _options.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final o = _options[i];
                      return GestureDetector(
                        onTap: () => _send(o),
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 15),
                          decoration: BoxDecoration(
                              color: cutePinkSoft,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: cuteInk, width: 2)),
                          child: Text(o,
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                  fontFamily: 'ZCOOLKuaiLe',
                                  fontSize: 15.5,
                                  height: 1.1,
                                  color: cutePink)),
                        ),
                      );
                    },
                  ),
                  if (!_chipsAtEnd)
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 6,
                      child: IgnorePointer(
                        child: Container(
                          width: 34,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.72),
                            ]),
                          ),
                          child: Icon(Icons.chevron_right,
                              size: 20, color: cutePink),
                        ),
                      ),
                    ),
                ]),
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
                      style: TextStyle(
                          fontFamily: 'ZCOOLKuaiLe',
                          fontSize: 17,
                          color: cuteInk),
                      decoration: InputDecoration(
                          hintText: human ? '给真人客服留言…' : '问问小me…',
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
            ],
          ]),
        ),
      ),
    );
  }
}

// 贴纸风评分星星: 粗描边+白边+小脸腮红, 点亮金黄/未点亮奶油灰
class _StickerStarPainter extends CustomPainter {
  _StickerStarPainter({required this.lit});
  final bool lit;
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 4;
    Path star(double scale) {
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final rad = i.isEven ? r * scale : r * 0.52 * scale;
        final a = -pi / 2 + i * pi / 5;
        final pt = Offset(c.dx + rad * cos(a), c.dy + rad * sin(a));
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      return path..close();
    }
    // 白边贴纸底
    canvas.drawPath(star(1.08),
        Paint()..color = Colors.white..style = PaintingStyle.fill);
    canvas.drawPath(
        star(1.08),
        Paint()
          ..color = cuteInk
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round);
    // 星体
    canvas.drawPath(
        star(0.92),
        Paint()
          ..color = lit ? const Color(0xFFFFC93C) : const Color(0xFFEDE6DA)
          ..style = PaintingStyle.fill);
    canvas.drawPath(
        star(0.92),
        Paint()
          ..color = cuteInk
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round);
    // 小脸
    final eye = Paint()..color = cuteInk;
    canvas.drawCircle(Offset(c.dx - 5, c.dy - 1), 1.9, eye);
    canvas.drawCircle(Offset(c.dx + 5, c.dy - 1), 1.9, eye);
    final mouth = Path()
      ..moveTo(c.dx - 3.5, c.dy + 3.5)
      ..quadraticBezierTo(c.dx, c.dy + (lit ? 7 : 5), c.dx + 3.5, c.dy + 3.5);
    canvas.drawPath(
        mouth,
        Paint()
          ..color = cuteInk
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round);
    if (lit) {
      final blush = Paint()..color = const Color(0xFFFF9EBB);
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(c.dx - 10, c.dy + 3), width: 7, height: 4.5),
          blush);
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(c.dx + 10, c.dy + 3), width: 7, height: 4.5),
          blush);
    }
  }
  @override
  bool shouldRepaint(_StickerStarPainter old) => old.lit != lit;
}
