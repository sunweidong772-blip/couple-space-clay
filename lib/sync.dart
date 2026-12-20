// 双人同步通道 — 与一起看片共用公开 MQTT 服务器 broker-cn.emqx.io
// 情侣码即频道后缀: 绑定后双方自动进入同一频道, 同步状态/报备/工具请求,
// 不用自建后端。正式公开运营建议换自有服务器 (公开频道知道码的人能进)。
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

class _BrokerConn {
  _BrokerConn(this.url);
  final String url;
  WebSocketChannel? ch;
  StreamSubscription? sub;
  Timer? ping;
  Timer? timeout;
  bool connected = false;
  int lastSeenMs = 0; // 最近收到任何包的时间, 半开连接看门狗用
  final List<int> buf = [];
  void dispose() {
    ping?.cancel();
    timeout?.cancel();
    sub?.cancel();
    try { ch?.sink.close(); } catch (_) {}
    ch = null;
    connected = false;
  }
}

/// 双节点同时连接: 国内节点 broker-cn 与全球节点 broker.emqx.io 都连,
/// 发布双发、接收去重。任一节点被运营商/VPN 挡住, 另一条还能通;
/// 旧版只连国内节点, 连不上就静默死亡, 双方永远显示不在线。
class CoupleMqtt {
  CoupleMqtt({required this.onMessage, required this.onStatus});
  final void Function(Map<String, dynamic>) onMessage;
  final void Function(bool connected) onStatus;

  static const brokers = [
    'wss://broker-cn.emqx.io:8084/mqtt',
    'wss://broker.emqx.io:8084/mqtt',
  ];
  final List<_BrokerConn> _conns = [];
  String _topic = '';
  bool _closed = false;

  int get connectedCount => _conns.where((c) => c.connected).length;
  bool get anyConnected => connectedCount > 0;

  static List<int> _encLen(int n) {
    final out = <int>[];
    var v = n;
    do {
      var b = v % 128;
      v ~/= 128;
      if (v > 0) b |= 0x80;
      out.add(b);
    } while (v > 0);
    return out;
  }

  static List<int> _encStr(String s) {
    final b = utf8.encode(s);
    return [b.length >> 8, b.length & 0xFF, ...b];
  }

  static Uint8List _packet(int type, List<int> payload) =>
      Uint8List.fromList([type, ..._encLen(payload.length), ...payload]);

  void connect(String topic, String clientId) {
    close();
    _closed = false;
    _topic = topic;
    for (var i = 0; i < brokers.length; i++) {
      final c = _BrokerConn(brokers[i]);
      _conns.add(c);
      try {
        c.ch = WebSocketChannel.connect(Uri.parse(c.url), protocols: ['mqtt']);
      } catch (_) {
        continue;
      }
      // 连接超时自愈: 8 秒没收到 CONNACK 就掐掉这条, 不无限等
      c.timeout = Timer(const Duration(seconds: 8), () {
        if (!c.connected && !_closed) {
          c.dispose();
          onStatus(anyConnected);
        }
      });
      c.sub = c.ch!.stream.listen(
        (data) {
          if (data is List<int>) _feed(c, data);
        },
        onError: (_) {
          c.connected = false;
          onStatus(anyConnected);
        },
        onDone: () {
          c.connected = false;
          if (!_closed) onStatus(anyConnected);
        },
      );
      final vh = [..._encStr('MQTT'), 4, 2, 0, 60];
      try {
        c.ch!.sink.add(_packet(0x10, [...vh, ..._encStr('$clientId-$i')]));
      } catch (_) {}
      c.lastSeenMs = DateTime.now().millisecondsSinceEpoch;
      c.ping = Timer.periodic(const Duration(seconds: 20), (_) {
        // 半开看门狗: 连着却 70 秒没收到任何包(PINGRESP 也没有),
        // 说明 socket 已被 NAT/VPN 悄悄掐死, 掐掉重连, 别把消息发进黑洞
        if (c.connected &&
            DateTime.now().millisecondsSinceEpoch - c.lastSeenMs > 70000) {
          c.dispose();
          if (!_closed) onStatus(anyConnected);
          return;
        }
        try {
          c.ch?.sink.add(Uint8List.fromList([0xC0, 0x00]));
        } catch (_) {}
      });
    }
  }

  void _feed(_BrokerConn c, List<int> data) {
    c.buf.addAll(data);
    while (true) {
      if (c.buf.length < 2) return;
      var idx = 1, mult = 1, rem = 0, complete = false;
      while (idx < c.buf.length && idx <= 5) {
        final b = c.buf[idx++];
        rem += (b & 0x7F) * mult;
        mult *= 128;
        if (b & 0x80 == 0) {
          complete = true;
          break;
        }
      }
      if (!complete || c.buf.length < idx + rem) return;
      final type = c.buf[0];
      final payload = c.buf.sublist(idx, idx + rem);
      c.buf.removeRange(0, idx + rem);
      _handle(c, type, payload);
    }
  }

  int _packetId = 0;
  int _nextPid() {
    _packetId = (_packetId + 1) & 0xFFFF;
    if (_packetId == 0) _packetId = 1;
    return _packetId;
  }

  void _handle(_BrokerConn c, int type, List<int> p) {
    c.lastSeenMs = DateTime.now().millisecondsSinceEpoch;
    if (type == 0x20) {
      c.timeout?.cancel();
      c.connected = true;
      // 主频道 + 收件箱子频道: 聊天/权限请求走保留消息, 对方离线也能补收
      try {
        c.ch?.sink.add(_packet(0x82, [
          0, 1, ..._encStr(_topic), 1, ..._encStr('$_topic/inbox/+'), 1,
        ]));
      } catch (_) {}
      onStatus(true);
    } else if (type & 0xF0 == 0x30) {
      if (p.length < 2) return;
      final tlen = (p[0] << 8) | p[1];
      if (2 + tlen > p.length) return;
      final topic = utf8.decode(p.sublist(2, 2 + tlen));
      var off = 2 + tlen;
      final qos = (type >> 1) & 0x3;
      if (qos > 0) {
        if (off + 2 > p.length) return;
        final pid = (p[off] << 8) | p[off + 1];
        off += 2;
        try {
          c.ch?.sink.add(Uint8List.fromList([0x40, 2, pid >> 8, pid & 0xFF]));
        } catch (_) {}
      }
      if (off > p.length) return;
      final body = p.sublist(off);
      if (body.isEmpty) return;
      try {
        final msg = jsonDecode(utf8.decode(body));
        if (msg is Map<String, dynamic>) {
          msg['_inboxTopic'] = topic.contains('/inbox/') ? topic : '';
          onMessage(msg);
        }
      } catch (_) {}
    }
  }

  void _sendAll(Uint8List packet) {
    for (final c in _conns) {
      try {
        c.ch?.sink.add(packet);
      } catch (_) {}
    }
  }

  void publish(Map<String, dynamic> msg) {
    _sendAll(
        _packet(0x30, [..._encStr(_topic), ...utf8.encode(jsonEncode(msg))]));
  }

  /// 可靠投递: QoS1 + 保留消息发到收件箱子频道, 对方不在线时
  /// broker 先存着, 对方下次上线订阅即收到, 收到后由对方清除保留。
  void publishReliable(Map<String, dynamic> msg, String msgId) {
    final pid = _nextPid();
    _sendAll(_packet(0x33, [
      ..._encStr('$_topic/inbox/$msgId'),
      pid >> 8, pid & 0xFF,
      ...utf8.encode(jsonEncode(msg)),
    ]));
  }

  /// 清除某条收件箱保留消息 (收到并处理后调用, 防重连重复投递)
  void clearRetained(String topic) {
    if (topic.isEmpty) return;
    final pid = _nextPid();
    _sendAll(_packet(0x33, [
      ..._encStr(topic),
      pid >> 8, pid & 0xFF,
    ]));
  }

  void close() {
    _closed = true;
    for (final c in _conns) {
      c.dispose();
    }
    _conns.clear();
  }
}

/// 绑定后的状态/报备/工具请求同步。Store 负责把回调接到 UI 状态上。
class SyncService {
  SyncService._();
  static final SyncService I = SyncService._();

  final String myId =
      'u${DateTime.now().millisecondsSinceEpoch % 1000000}${Random().nextInt(9999)}';
  CoupleMqtt? _mqtt;
  Timer? _reconnect;
  bool _wantConnected = false;
  String code = '';
  String me = '';
  bool connected = false;
  Timer? _heartbeat;

  void Function(Map<String, dynamic> msg)? onPartner;
  /// 一起看片页接收回调 (Store 收到 watch_event 时转发)
  static void Function(Map<String, dynamic>)? watchHandler;
  void Function(bool connected)? onConn;
  /// 备用通道钩子: 每条发出的消息同时经 Supabase 实时广播发一份,
  /// MQTT 两条节点都被挡时聊天/在线/定位还能到 (接收端按 mid/ts 去重)
  void Function(Map<String, dynamic> msg)? onPublish;
  int get brokerCount => _mqtt?.connectedCount ?? 0;
  final Set<String> _seenKeys = {};
  Map<String, dynamic> Function()? statusProvider;
  List<String> Function()? checkinProvider;

  bool get active => code.isNotEmpty;

  void start(String coupleCode, String myName) {
    if (coupleCode.isEmpty) return;
    _wantConnected = true;
    if (code == coupleCode && _mqtt != null) {
      me = myName;
      // 已断线立刻重连, 不等定时器
      if (!connected) _connect();
      return;
    }
    code = coupleCode;
    me = myName;
    _connect();
  }

  void _scheduleReconnect() {
    if (!_wantConnected || code.isEmpty) return;
    _reconnect?.cancel();
    _reconnect = Timer(const Duration(seconds: 5), () {
      if (_wantConnected && code.isNotEmpty && !connected) _connect();
    });
  }

  /// 统一收消息入口 (MQTT 双节点 + Supabase 备用通道共用, 先去重)
  void handleIncoming(Map<String, dynamic> m) {
    if (m['from'] == myId) return; // 自己的保留消息留给对方清
    if (m['type'] == 'ack') {
      final done = _pendingAck.remove('${m['ackMid'] ?? ''}');
      if (done != null) done.$4?.call(); // 对方真收到才清待发队列 (定位提醒靠这个)
      return;
    }
    final mid = m['mid'] as String? ?? '';
    final key = mid.isNotEmpty
        ? 'mid:$mid'
        : '${m['from']}|${m['type']}|${m['ts']}';
    // member 是服务端保留消息(无 ts), 不去重, 每次开通都要处理
    // chat/report 也不许被内存去重挡住: 第一通道(MQTT/Realtime)处理时
    // 若未落盘/抛错, 数据库通道重投必须能补显示, 时间线本身会去重。
    // 2026-12-18 实测: 测试123 入库且回执已发, 但接收端没显示。
    final seenBefore = !_seenKeys.add(key);
    final dup = seenBefore &&
        !const {'member', 'chat', 'report', 'quiz', 'truth', 'truth_answer', 'mood', 'geofence_event'}.contains(m['type']);
    if (_seenKeys.length > 500) _seenKeys.remove(_seenKeys.first);
    if (!dup) onPartner?.call(m);
    // 处理完再回执: 旧版先回执后处理, 处理被吞发送方也停重试
    if (mid.isNotEmpty &&
        const {'chat', 'consent_request', 'consent_reply', 'checkin',
          'consent_state', 'quiz', 'truth', 'truth_answer',
          'mood', 'geofence_event'}.contains(m['type'])) {
      publish({'type': 'ack', 'ackMid': mid});
    }
    if (dup) return;
    final inboxTopic = m['_inboxTopic'] as String? ?? '';
    if (inboxTopic.isNotEmpty) _mqtt?.clearRetained(inboxTopic);
    // 对方上线/打招呼时回一份自己的状态, 让对方立刻看到 WiFi/电量/位置
    if (m['type'] == 'hello') {
      publishStatus();
      final ds = checkinProvider?.call();
      if (ds != null && ds.isNotEmpty) publishCheckinState(ds);
    }
  }

  /// 前台恢复/每分钟检查时调用: 断了立刻重连, 连着就打招呼刷在线
  void ensureConnected() {
    if (!_wantConnected || code.isEmpty) return;
    if (!connected) {
      _connect();
    } else {
      publish({'type': 'hello'});
      publishStatus();
    }
  }

  void _connect() {
    _mqtt?.close();
    _mqtt = CoupleMqtt(
      onMessage: handleIncoming,
      onStatus: (ok) {
        connected = ok;
        onConn?.call(ok);
        if (ok) {
          _reconnect?.cancel();
          // 断线期间排队的可靠消息先补发
          final pending = List.of(_pendingReliable);
          _pendingReliable.clear();
          for (final (msg, id) in pending) {
            _mqtt?.publishReliable(msg, id);
          }
          publish({'type': 'hello'});
          publishStatus();
        } else {
          // 断线自动重连: 旧版断了就再也连不上, 绑定确认/聊天全停
          _scheduleReconnect();
        }
      },
    );
    _mqtt!.connect('xfk-couple-sync/$code', 'xfk-sync-$myId');
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
      if (connected) {
        publishStatus();
      } else if (_wantConnected && code.isNotEmpty) {
        _connect(); // 断线自愈: 每30秒重试, 不再一断到底
      }
    });
  }

  void stop() {
    _pendingAck.clear();
    _retryTimer?.cancel();
    _retryTimer = null;
    _wantConnected = false;
    _reconnect?.cancel();
    code = '';
    connected = false;
    _heartbeat?.cancel();
    _mqtt?.close();
    _mqtt = null;
  }

  void publish(Map<String, dynamic> msg) {
    if (!active) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final full = {
      ...msg,
      'from': myId,
      'name': me,
      'ts': ts,
      // 每条消息都带唯一 mid: MQTT 双节点 + Realtime + 数据库
      // 三通道同 mid 去重, 数据库入库也靠它防重复
      'mid': (msg['mid'] as String?)?.isNotEmpty == true
          ? msg['mid']
          : '$myId-$ts-${_seq++}',
    };
    _mqtt?.publish(full);
    onPublish?.call(full); // Realtime + 数据库通道同步一份
  }

  /// 只走自有服务器通道 (Supabase 数据库 + 实时广播), 不经公开 MQTT。
  /// 一起看片用: 公开 broker 在部分网络连不上, 自有通道与登录同域名。
  void publishOwnOnly(Map<String, dynamic> msg) {
    if (!active) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final full = {
      ...msg,
      'from': myId,
      'name': me,
      'ts': ts,
      'mid': (msg['mid'] as String?)?.isNotEmpty == true
          ? msg['mid']
          : '$myId-$ts-${_seq++}',
    };
    onPublish?.call(full);
  }

  void publishStatus() {
    final s = statusProvider?.call();
    if (s == null) return;
    publish({'type': 'status', ...s});
  }

  String _lastProfileKey = '';
  void publishProfile(String gender, String callName, String taCall) {
    // 没变不重发: 旧版每次查绑定/同步资料都发一份, 数据库通道刷屏
    final k = '$gender|$callName|$taCall';
    if (k == _lastProfileKey) return;
    _lastProfileKey = k;
    publish({
      'type': 'profile',
      'gender': gender,
      'callName': callName,
      'taCall': taCall,
    });
  }

  int _seq = 0;
  final List<(Map<String, dynamic>, String)> _pendingReliable = [];
  // 已发但没收到对方回执的可靠消息: 定时重发, 直到回执或重试上限
  final Map<String, (Map<String, dynamic>, int, int, void Function()?)> _pendingAck = {};
  Timer? _retryTimer;

  void _ensureRetryTimer() {
    _retryTimer ??= Timer.periodic(const Duration(seconds: 12), (_) {
      if (_pendingAck.isEmpty) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final e in _pendingAck.entries.toList()) {
        final (msg, tries, last, onAck) = e.value;
        if (tries >= 25) {
          _pendingAck.remove(e.key);
          continue;
        }
        if (now - last < 12000) continue;
        _pendingAck[e.key] = (msg, tries + 1, now, onAck);
        if (connected) _mqtt?.publishReliable(msg, e.key);
        // 主频道+备用通道再发一份, 对方按 mid 去重
        final copy = Map<String, dynamic>.from(msg)
          ..remove('from')..remove('name')..remove('ts');
        publish(copy);
      }
    });
  }

  /// 聊天/权限请求等必须送达的消息: 保留消息离线补投, 带唯一 id 防重复
  void publishReliable(Map<String, dynamic> msg,
      {String? fixedId, void Function()? onAck}) {
    if (!active) return;
    // fixedId: 待发队列重发用同一 mid, 对方时间线去重不重复提醒
    final id = fixedId ?? '$myId-${DateTime.now().millisecondsSinceEpoch}-${_seq++}';
    final full = {
      ...msg,
      'from': myId,
      'name': me,
      'ts': DateTime.now().millisecondsSinceEpoch,
      'mid': id,
    };
    _pendingAck[id] =
        (full, 0, DateTime.now().millisecondsSinceEpoch, onAck);
    _ensureRetryTimer();
    if (connected) {
      _mqtt?.publishReliable(full, id);
    } else {
      _pendingReliable.add((full, id));
      _scheduleReconnect();
    }
    // 同时走主频道即时投递 (对方在线时更快), 对方按 mid 去重
    publish({...msg, 'mid': id});
  }

  void publishReport(String text) => publish({'type': 'report', 'text': text});

  void publishChat(String text) =>
      publishReliable({'type': 'chat', 'text': text});

  void publishCheckin(String date) =>
      publishReliable({'type': 'checkin', 'date': date});

  String _lastCheckinKey = '';
  void publishCheckinState(List<String> dates) {
    final k = dates.join(',');
    if (k == _lastCheckinKey) return; // 没变不重发, 防数据库刷屏
    _lastCheckinKey = k;
    publish({'type': 'checkin_state', 'dates': dates});
  }

  void publishToolRequest(String tool) =>
      publish({'type': 'tool_request', 'tool': tool});

  void publishToolReply(String tool, bool accepted) =>
      publish({'type': 'tool_reply', 'tool': tool, 'accepted': accepted});
}
