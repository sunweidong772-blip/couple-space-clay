// 双人同步通道 — 与一起看片共用公开 MQTT 服务器 broker-cn.emqx.io
// 情侣码即频道后缀: 绑定后双方自动进入同一频道, 同步状态/报备/工具请求,
// 不用自建后端。正式公开运营建议换自有服务器 (公开频道知道码的人能进)。
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

class CoupleMqtt {
  CoupleMqtt({required this.onMessage, required this.onStatus});
  final void Function(Map<String, dynamic>) onMessage;
  final void Function(bool connected) onStatus;

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _ping;
  String _topic = '';
  final List<int> _buf = [];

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
    _topic = topic;
    _buf.clear();
    try {
      _ch = WebSocketChannel.connect(
        Uri.parse('wss://broker-cn.emqx.io:8084/mqtt'),
        protocols: ['mqtt'],
      );
    } catch (_) {
      onStatus(false);
      return;
    }
    _sub = _ch!.stream.listen(
      (data) {
        if (data is List<int>) _feed(data);
      },
      onError: (_) => onStatus(false),
      onDone: () => onStatus(false),
    );
    final vh = [..._encStr('MQTT'), 4, 2, 0, 60];
    _ch!.sink.add(_packet(0x10, [...vh, ..._encStr(clientId)]));
    _ping = Timer.periodic(const Duration(seconds: 30), (_) {
      try {
        _ch?.sink.add(Uint8List.fromList([0xC0, 0x00]));
      } catch (_) {}
    });
  }

  void _feed(List<int> data) {
    _buf.addAll(data);
    while (true) {
      if (_buf.length < 2) return;
      var idx = 1, mult = 1, rem = 0, complete = false;
      while (idx < _buf.length && idx <= 5) {
        final b = _buf[idx++];
        rem += (b & 0x7F) * mult;
        mult *= 128;
        if (b & 0x80 == 0) {
          complete = true;
          break;
        }
      }
      if (!complete || _buf.length < idx + rem) return;
      final type = _buf[0];
      final payload = _buf.sublist(idx, idx + rem);
      _buf.removeRange(0, idx + rem);
      _handle(type, payload);
    }
  }

  void _handle(int type, List<int> p) {
    if (type == 0x20) {
      _ch?.sink.add(_packet(0x82, [0, 1, ..._encStr(_topic), 0]));
      onStatus(true);
    } else if (type & 0xF0 == 0x30) {
      if (p.length < 2) return;
      final tlen = (p[0] << 8) | p[1];
      var off = 2 + tlen;
      final qos = (type >> 1) & 0x3;
      if (qos > 0) off += 2;
      if (off > p.length) return;
      try {
        final msg = jsonDecode(utf8.decode(p.sublist(off)));
        if (msg is Map<String, dynamic>) onMessage(msg);
      } catch (_) {}
    }
  }

  void publish(Map<String, dynamic> msg) {
    try {
      _ch?.sink.add(
        _packet(0x30, [..._encStr(_topic), ...utf8.encode(jsonEncode(msg))]),
      );
    } catch (_) {}
  }

  void close() {
    _ping?.cancel();
    _sub?.cancel();
    try {
      _ch?.sink.close();
    } catch (_) {}
    _ch = null;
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
  void Function(bool connected)? onConn;
  Map<String, dynamic> Function()? statusProvider;
  List<String> Function()? checkinProvider;

  bool get active => code.isNotEmpty;

  void start(String coupleCode, String myName) {
    if (coupleCode.isEmpty) return;
    _wantConnected = true;
    if (code == coupleCode && _mqtt != null) {
      me = myName;
      // 已断线但对象还在时也要重连, 旧版直接 return 会永远收不到对方消息
      if (!connected) _scheduleReconnect();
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

  void _connect() {
    _mqtt?.close();
    _mqtt = CoupleMqtt(
      onMessage: (m) {
        if (m['from'] == myId) return;
        onPartner?.call(m);
        // 对方上线/打招呼时回一份自己的状态, 让对方立刻看到 WiFi/电量/位置
        if (m['type'] == 'hello') {
          publishStatus();
          final ds = checkinProvider?.call();
          if (ds != null && ds.isNotEmpty) publishCheckinState(ds);
        }
      },
      onStatus: (ok) {
        connected = ok;
        onConn?.call(ok);
        if (ok) {
          _reconnect?.cancel();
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
      if (connected) publishStatus();
    });
  }

  void stop() {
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
    _mqtt?.publish({
      ...msg,
      'from': myId,
      'name': me,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void publishStatus() {
    final s = statusProvider?.call();
    if (s == null) return;
    publish({'type': 'status', ...s});
  }

  void publishProfile(String gender, String callName, String taCall) =>
      publish({
        'type': 'profile',
        'gender': gender,
        'callName': callName,
        'taCall': taCall,
      });

  void publishReport(String text) => publish({'type': 'report', 'text': text});

  void publishChat(String text) => publish({'type': 'chat', 'text': text});

  void publishCheckin(String date) =>
      publish({'type': 'checkin', 'date': date});

  void publishCheckinState(List<String> dates) =>
      publish({'type': 'checkin_state', 'dates': dates});

  void publishToolRequest(String tool) =>
      publish({'type': 'tool_request', 'tool': tool});

  void publishToolReply(String tool, bool accepted) =>
      publish({'type': 'tool_reply', 'tool': tool, 'accepted': accepted});
}
