// 一起看片 — 真同步播放
// 同步通道: 公开 MQTT 服务器 broker-cn.emqx.io (EMQX 官方公共 broker),
//           MQTT 3.1.1 over WSS, 房间码即 topic 后缀, 无需自建后端。
// 视频: video_player (BSD-3) 播放 mp4 / m3u8 直链; 预置走国内可达 CDN
// (阿里云 alicdn / jsDelivr gcore 节点), 旧版 archive.org 国内打不开。
// 绑定情侣码后自动配对 (房间=情侣码, 不用再输): 选片/搜片分享、
// 播放/暂停/拖进度同步、弹幕与聊天同步。片库为国内可达预置片单。
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'sticker.dart';

Color get _cream => AimelyPalette.bg;
Color get _ink => cuteInk;
Color get _subInk => cuteSub;
Color get _pink => cutePink;
Color get _pinkSoft => cutePinkSoft;
const _green = Color(0xFF2F9E63);
Color get _yellowSoft => cuteYellowSoft;

// ---------- 极简 MQTT 3.1.1 客户端 (QoS 0, over WebSocket) ----------

class _Mqtt {
  _Mqtt({required this.onMessage, required this.onStatus});
  final void Function(Map<String, dynamic>) onMessage;
  final void Function(bool connected) onStatus;

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _ping;
  Timer? _connTimeout;
  String _topic = '';
  String _room = '';
  String _clientId = '';
  int _brokerIdx = 0;
  bool _connacked = false;
  bool _closed = false;
  final List<int> _buf = [];
  // 双节点: 国内节点连不上自动切全球节点 (旧版只连 broker-cn,
  // WSS 挂住不报错就永远「正在连接同步服务器」)
  static const _brokers = [
    'wss://broker-cn.emqx.io:8084/mqtt',
    'wss://broker.emqx.io:8084/mqtt',
  ];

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

  void connect(String room, String clientId) {
    _room = room;
    _clientId = clientId;
    _brokerIdx = 0;
    _closed = false;
    _tryConnect();
  }

  void _tryConnect() {
    _connTimeout?.cancel();
    _ping?.cancel();
    _sub?.cancel();
    try { _ch?.sink.close(); } catch (_) {}
    _ch = null;
    _connacked = false;
    _topic = 'xfk-couple-watch/$_room';
    _buf.clear();
    try {
      _ch = WebSocketChannel.connect(
        Uri.parse(_brokers[_brokerIdx]),
        protocols: ['mqtt'],
      );
    } catch (_) {
      _failover();
      return;
    }
    _sub = _ch!.stream.listen(
      (data) {
        if (data is List<int>) _feed(data);
      },
      onError: (_) => _failover(),
      onDone: () => _failover(),
    );
    final vh = [..._encStr('MQTT'), 4, 2, 0, 60];
    try {
      _ch!.sink.add(_packet(0x10, [...vh, ..._encStr(_clientId)]));
    } catch (_) {
      _failover();
      return;
    }
    // 连接超时: 8秒没 CONNACK 就切下一个节点, 两个都失败报断开触发重试
    _connTimeout = Timer(const Duration(seconds: 8), () {
      if (!_connacked && !_closed) _failover();
    });
    _ping = Timer.periodic(const Duration(seconds: 30), (_) {
      try {
        _ch?.sink.add(Uint8List.fromList([0xC0, 0x00]));
      } catch (_) {}
    });
  }

  void _failover() {
    if (_closed) return;
    if (_connacked) {
      // 已连上后断线: 直接报断开, 页面自动重连
      _connacked = false;
      onStatus(false);
      return;
    }
    _brokerIdx++;
    if (_brokerIdx < _brokers.length) {
      _tryConnect();
    } else {
      onStatus(false);
    }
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
      _connacked = true;
      _connTimeout?.cancel();
      // CONNACK -> SUBSCRIBE
      _ch?.sink.add(_packet(0x82, [0, 1, ..._encStr(_topic), 1]));
      onStatus(true);
    } else if (type & 0xF0 == 0x30) {
      // PUBLISH
      if (p.length < 2) return;
      final tlen = (p[0] << 8) | p[1];
      var off = 2 + tlen;
      final qos = (type >> 1) & 0x3;
      if (qos > 0) {
        if (off + 2 > p.length) return;
        final pid = (p[off] << 8) | p[off + 1];
        off += 2;
        try {
          _ch?.sink.add(Uint8List.fromList([0x40, 2, pid >> 8, pid & 0xFF]));
        } catch (_) {}
      }
      if (off > p.length) return;
      try {
        final msg = jsonDecode(utf8.decode(p.sublist(off)));
        if (msg is Map<String, dynamic>) onMessage(msg);
      } catch (_) {}
    }
  }

  int _pid = 0;

  /// 控制类消息 QoS1 保证送达 (旧版 QoS0 丢包就不同步)
  void publish(Map<String, dynamic> msg) {
    try {
      _pid = (_pid + 1) & 0xFFFF;
      if (_pid == 0) _pid = 1;
      _ch?.sink.add(_packet(0x32, [
        ..._encStr(_topic),
        _pid >> 8, _pid & 0xFF,
        ...utf8.encode(jsonEncode(msg)),
      ]));
    } catch (_) {}
  }

  void close() {
    _closed = true;
    _connTimeout?.cancel();
    _ping?.cancel();
    _sub?.cancel();
    try {
      _ch?.sink.close();
    } catch (_) {}
    _ch = null;
  }
}

// ---------- 一起看片页面 ----------

class _Preset {
  const _Preset(this.title, this.url);
  final String title;
  final String url;
}

const _presets = [
  _Preset('阿里云示例片（国内源）',
      'https://player.alicdn.com/video/aliyunmedia.mp4'),
  _Preset('大雄兔 Big Buck Bunny（国内 CDN）',
      'https://gcore.jsdelivr.net/gh/mediaelement/mediaelement-files@master/big_buck_bunny.mp4'),
  _Preset('辛特尔 Sintel 预告',
      'https://media.w3.org/2010/05/sintel/trailer.mp4'),
  _Preset('海洋 Oceans',
      'https://vjs.zencdn.net/v/oceans.mp4'),
  _Preset('花开延时（短片）',
      'https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4'),
];

class _Chat {
  const _Chat(this.name, this.text, this.mine);
  final String name;
  final String text;
  final bool mine;
}

class _Danmaku {
  _Danmaku(this.text, this.lane, this.id);
  final String text;
  final int lane;
  final int id;
}

class WatchPage extends StatefulWidget {
  const WatchPage({
    super.key,
    required this.me,
    required this.ta,
    required this.defaultRoom,
  });
  final String me;
  final String ta;
  final String defaultRoom;

  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> {
  final String _myId =
      'u${DateTime.now().millisecondsSinceEpoch % 1000000}${Random().nextInt(9999)}';
  late final TextEditingController _roomCtrl =
      TextEditingController(text: widget.defaultRoom);
  final _urlCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  List<_Preset> _searchResults = [];
  bool _searching = false;
  String _searchHint = '';
  final _chatCtrl = TextEditingController();
  final _chatScroll = ScrollController();

  _Mqtt? _mqtt;
  bool _connected = false;
  bool _connectFailed = false;
  int _connectAttempts = 0;
  bool _partnerOnline = false;
  DateTime? _partnerSeen;

  VideoPlayerController? _vc;
  String _curUrl = '';
  String _curTitle = '';
  bool _loading = false;
  String? _loadError;
  bool _dragging = false;
  double _dragValue = 0;
  int _lastSecond = -1;
  bool _lastPlaying = false;

  final List<_Chat> _chats = [];
  final List<_Danmaku> _danmaku = [];
  int _dmSeq = 0;
  Timer? _heartbeat;
  Timer? _reconnect;
  int _lastRemoteApply = 0;
  int _lastControlAt = 0; // 我最后操作时间, 心跳状态只由操作方/播放方发, 防互抢

  @override
  void initState() {
    super.initState();
    _joinRoom();
    _loadVideo(_presets.first.url, _presets.first.title, share: false);
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_connected) return;
      final playing = _vc?.value.isPlaying ?? false;
      final recentControl =
          DateTime.now().millisecondsSinceEpoch - _lastControlAt < 30000;
      // 只由播放方/刚操作方发状态心跳, 双方都发会互相 seek 打架
      if (playing || recentControl) _sendState();
    });
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    _reconnect?.cancel();
    _mqtt?.close();
    _vc?.removeListener(_onVc);
    _vc?.dispose();
    _roomCtrl.dispose();
    _urlCtrl.dispose();
    _searchCtrl.dispose();
    _chatCtrl.dispose();
    _chatScroll.dispose();
    super.dispose();
  }

  // ----- 同步 -----

  void _joinRoom() {
    final room = _roomCtrl.text.trim().replaceAll(RegExp(r'\s+'), '');
    if (room.isEmpty) return;
    setState(() {
      _connected = false;
      _connectFailed = false;
      _connectAttempts++;
      _partnerOnline = false;
    });
    _mqtt?.close();
    _mqtt = _Mqtt(onMessage: _onRemote, onStatus: (ok) {
      if (!mounted) return;
      setState(() {
        _connected = ok;
        _connectFailed = !ok;
        if (ok) _connectAttempts = 0;
      });
      if (ok) {
        _reconnect?.cancel();
        _mqtt?.publish({'type': 'hello', 'from': _myId, 'name': widget.me});
        _sysChat('已按情侣码自动配对，${widget.ta} 打开一起看片就会进同一房间');
      } else {
        // 断线自动重连 (旧版断了就再也不同步)
        _reconnect?.cancel();
        _reconnect = Timer(const Duration(seconds: 5), () {
          if (mounted && !_connected) _joinRoom();
        });
      }
    });
    _mqtt!.connect(room, 'xfk-$_myId');
  }

  Map<String, dynamic> _base(String type) => {
        'type': type,
        'from': _myId,
        'name': widget.me,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };

  void _sendState() {
    final vc = _vc;
    _mqtt?.publish({
      ..._base('state'),
      'url': _curUrl,
      'title': _curTitle,
      'pos': vc?.value.position.inMilliseconds ?? 0,
      'playing': vc?.value.isPlaying ?? false,
    });
  }

  void _publishControl(String type) {
    final vc = _vc;
    if (vc == null) return;
    _lastControlAt = DateTime.now().millisecondsSinceEpoch;
    _mqtt?.publish({
      ..._base(type),
      'pos': vc.value.position.inMilliseconds,
      'playing': vc.value.isPlaying,
    });
  }

  Future<void> _onRemote(Map<String, dynamic> m) async {
    if (!mounted || m['from'] == _myId) return;
    final type = m['type'] as String? ?? '';
    final name = m['name'] as String? ?? widget.ta;
    setState(() {
      _partnerOnline = true;
      _partnerSeen = DateTime.now();
    });
    switch (type) {
      case 'hello':
        _sysChat('$name 进入了房间');
        _sendState();
        break;
      case 'chat':
        final text = m['text'] as String? ?? '';
        if (text.isNotEmpty) {
          _addChat(_Chat(name, text, false));
          _fireDanmaku(text);
        }
        break;
      case 'video':
        final url = m['url'] as String? ?? '';
        final title = m['title'] as String? ?? '对方选的片子';
        if (url.isNotEmpty && url != _curUrl) {
          _sysChat('$name 换了一部片子：$title');
          await _loadVideo(url, title, share: false);
        }
        break;
      case 'play':
      case 'pause':
      case 'seek':
      case 'state':
        await _applyRemotePlayback(m, type, name);
        break;
    }
  }

  Future<void> _applyRemotePlayback(
      Map<String, dynamic> m, String type, String name) async {
    final url = m['url'] as String? ?? '';
    if (type == 'state' && url.isNotEmpty && url != _curUrl) {
      await _loadVideo(url, m['title'] as String? ?? '对方选的片子', share: false);
    }
    final vc = _vc;
    if (vc == null || !vc.value.isInitialized) return;
    final remotePos = (m['pos'] as num?)?.toInt() ?? 0;
    final remoteTs = (m['ts'] as num?)?.toInt() ?? 0;
    final playing = type == 'play'
        ? true
        : type == 'pause'
            ? false
            : (m['playing'] as bool? ?? vc.value.isPlaying);
    final now = DateTime.now().millisecondsSinceEpoch;
    var target = remotePos;
    if (playing && remoteTs > 0) {
      final elapsed = now - remoteTs;
      if (elapsed > 0 && elapsed < 15000) target += elapsed;
    }
    final drift = (vc.value.position.inMilliseconds - target).abs();
    final needSeek = type != 'state' ? drift > 800 : drift > 2500;
    final needPlayPause = vc.value.isPlaying != playing;
    if (!needSeek && !needPlayPause) return;
    if (type == 'state' && now - _lastRemoteApply < 2000) return;
    _lastRemoteApply = now;
    if (needSeek) {
      await vc.seekTo(Duration(milliseconds: target));
    }
    if (playing && !vc.value.isPlaying) {
      await vc.play();
    } else if (!playing && vc.value.isPlaying) {
      await vc.pause();
    }
    if (type == 'play') _sysChat('$name 按了播放');
    if (type == 'pause') _sysChat('$name 暂停了');
    if (type == 'seek') _sysChat('$name 拖动了进度');
  }

  // ----- 视频 -----

  Future<void> _loadVideo(String url, String title,
      {required bool share}) async {
    setState(() {
      _loading = true;
      _loadError = null;
      _curUrl = url;
      _curTitle = title;
    });
    final old = _vc;
    old?.removeListener(_onVc);
    final vc = VideoPlayerController.networkUrl(Uri.parse(url));
    _vc = vc;
    try {
      await vc.initialize();
      vc.addListener(_onVc);
      if (mounted) setState(() => _loading = false);
      if (share) {
        _lastControlAt = DateTime.now().millisecondsSinceEpoch;
        _mqtt?.publish(
            {..._base('video'), 'url': url, 'title': title});
        _sysChat('你选了《$title》，已同步给对方');
        _sendState();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '视频加载失败，检查链接是不是 mp4 / m3u8 直链、网络是否正常';
        });
      }
    }
    await old?.dispose();
  }

  void _onVc() {
    final vc = _vc;
    if (!mounted || vc == null) return;
    final sec = vc.value.position.inSeconds;
    if (sec != _lastSecond || vc.value.isPlaying != _lastPlaying) {
      _lastSecond = sec;
      _lastPlaying = vc.value.isPlaying;
      setState(() {});
    }
  }

  Future<void> _togglePlay() async {
    final vc = _vc;
    if (vc == null || !vc.value.isInitialized) return;
    if (vc.value.isPlaying) {
      await vc.pause();
      _publishControl('pause');
    } else {
      await vc.play();
      _publishControl('play');
    }
    setState(() {});
  }

  Future<void> _seekBy(int seconds) async {
    final vc = _vc;
    if (vc == null || !vc.value.isInitialized) return;
    final target = vc.value.position + Duration(seconds: seconds);
    await vc.seekTo(target < Duration.zero ? Duration.zero : target);
    _publishControl('seek');
  }

  // ----- 聊天 / 弹幕 -----

  void _sysChat(String text) => _addChat(_Chat('系统', text, false));

  void _addChat(_Chat c) {
    if (!mounted) return;
    setState(() => _chats.add(c));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScroll.hasClients) {
        _chatScroll.animateTo(_chatScroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut);
      }
    });
  }

  void _fireDanmaku(String text) {
    final dm = _Danmaku(text, _dmSeq % 4, _dmSeq++);
    setState(() => _danmaku.add(dm));
    Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => _danmaku.removeWhere((d) => d.id == dm.id));
    });
  }

  void _sendChat() {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty) return;
    _chatCtrl.clear();
    _addChat(_Chat(widget.me, text, true));
    _fireDanmaku(text);
    _mqtt?.publish({..._base('chat'), 'text': text});
  }

  // ----- 网络资源搜索 (archive.org 公开影视库, 可直接播放的 mp4) -----

  Future<void> _search() async {
    final q = _searchCtrl.text.trim().toLowerCase();
    // archive.org 国内打不开, 改为国内片库内搜索 + 自定义直链
    final results = _presets
        .where((p) => q.isEmpty || p.title.toLowerCase().contains(q))
        .toList();
    setState(() {
      _searching = false;
      _searchResults = results;
      _searchHint = results.isEmpty
          ? '片库里没这部，粘贴 mp4/m3u8 直链也能同步看'
          : '点一部就同步播放给对方（国内源）';
    });
  }

  Future<void> _playSearchResult(_Preset p) async {
    _loadVideo(p.url, p.title, share: true);
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  // ----- UI -----

  @override
  Widget build(BuildContext context) {
    final vc = _vc;
    final ready = vc != null && vc!.value.isInitialized;
    final pos = ready ? vc!.value.position : Duration.zero;
    final dur = ready ? vc!.value.duration : Duration.zero;
    final sliderVal = _dragging
        ? _dragValue
        : (dur.inMilliseconds == 0
            ? 0.0
            : pos.inMilliseconds / dur.inMilliseconds);
    return Scaffold(
      backgroundColor: _cream,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: _ink,
        leading: Builder(
          builder: (ctx) => GestureDetector(
            onTap: () => Navigator.of(ctx).maybePop(),
            child: const Center(
              child: RotatedBox(
                quarterTurns: 2,
                child: StickerIcon('chevron', size: 30, bare: true),
              ),
            ),
          ),
        ),
        title: Row(children: [
          Text('一起看片',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 21, color: _ink)),
          SizedBox(width: 8),
          StickerIcon('movie', size: 40),
        ]),
      ),
      body: CuteBackground(
        child: SafeArea(
        child: Column(
          children: [
            // 自动配对条: 绑定情侣码后直接同房间, 不用输房间码
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: _pinkSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Row(
                  children: [
                    const StickerIcon('linkPair', size: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.defaultRoom.isEmpty
                            ? '还没绑定另一半：先去双人绑定，绑定后这里自动配对'
                            : '已与 ${widget.ta} 自动配对 · 情侣码 ${widget.defaultRoom}',
                        style: TextStyle(
                            color: _ink, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: _connected ? cuteGreenSoft : _pinkSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Row(
                children: [
                  Container(
                      width: 10, height: 10,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _connected ? const Color(0xFF3ECF7A) : Colors.redAccent,
                          boxShadow: [BoxShadow(color: (_connected ? const Color(0xFF3ECF7A) : Colors.redAccent).withValues(alpha: 0.35), blurRadius: 0, spreadRadius: 4)])),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _connected
                          ? (_partnerOnline
                              ? '已连接 · ${widget.ta} 也在看'
                              : '已连接 · 等 ${widget.ta} 打开一起看片自动进来')
                          : _connectFailed
                              ? '同步服务器连接失败，5秒后自动重试（第 $_connectAttempts 次）'
                              : '正在连接同步服务器…',
                      style: TextStyle(color: _subInk, fontSize: 12),
                    ),
                  ),
                  if (!_connected)
                    TextButton(
                      onPressed: _joinRoom,
                      child: const Text('立即重试'),
                    ),
                ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // 播放器
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: AspectRatio(
                  aspectRatio: ready && vc!.value.aspectRatio > 0
                      ? vc!.value.aspectRatio
                      : 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft, end: Alignment.bottomRight,
                            colors: [AimelyPalette.deep, cutePink, cutePink2]),
                        ),
                      ),
                      if (ready) VideoPlayer(vc),
                      if (_loading)
                        Center(
                            child: CircularProgressIndicator(color: _pink)),
                      if (_loadError != null)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(_loadError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white)),
                          ),
                        ),
                      // 弹幕层
                      for (final dm in _danmaku)
                        Positioned(
                          top: 12.0 + dm.lane * 30,
                          left: 0,
                          right: 0,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(dm.id),
                            tween: Tween(begin: 1, end: -1),
                            duration: const Duration(seconds: 6),
                            builder: (_, v, child) => Align(
                              alignment: Alignment(v, 0),
                              child: child,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(dm.text,
                                  style: TextStyle(
                                      color: _subInk, fontSize: 13, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      if (ready && !vc!.value.isPlaying && !_loading)
                        Center(
                          child: GestureDetector(
                            onTap: _togglePlay,
                            child: const StickerIcon('play', size: 86),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // 控制条
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(_curTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontWeight: FontWeight.w700, color: _ink)),
                      ),
                      Text('${_fmt(pos)} / ${_fmt(dur)}',
                          style:
                              TextStyle(color: _subInk, fontSize: 12)),
                    ],
                  ),
                  Slider(
                    value: sliderVal.clamp(0, 1),
                    activeColor: _pink, inactiveColor: _pinkSoft, thumbColor: Colors.white,
                    onChanged: ready
                        ? (v) => setState(() {
                              _dragging = true;
                              _dragValue = v;
                            })
                        : null,
                    onChangeEnd: ready
                        ? (v) async {
                            setState(() => _dragging = false);
                            await vc!.seekTo(Duration(
                                milliseconds:
                                    (v * dur.inMilliseconds).round()));
                            _publishControl('seek');
                          }
                        : null,
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: ready ? () => _seekBy(-10) : null,
                        child: const StickerIcon('back', size: 52),
                      ),
                      const SizedBox(width: 14),
                      GestureDetector(
                        onTap: ready ? _togglePlay : null,
                        child: StickerIcon(
                            ready && vc!.value.isPlaying ? 'pause' : 'play',
                            size: 72),
                      ),
                      const SizedBox(width: 14),
                      GestureDetector(
                        onTap: ready ? () => _seekBy(10) : null,
                        child: const StickerIcon('fwd', size: 52),
                      ),
                      const SizedBox(width: 8),
                      Text('任一方操作都会同步给对方',
                          style: TextStyle(color: _subInk, fontSize: 11)),
                    ],
                  ),
                ],
              ),
            ),
            // 选片
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final p in _presets)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(p.title),
                        selected: _curUrl == p.url,
                        selectedColor: _pinkSoft,
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white, width: 2),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999)),
                        labelStyle: TextStyle(
                            color: _curUrl == p.url ? _pink : _ink,
                            fontWeight: FontWeight.w800),
                        onSelected: (_) =>
                            _loadVideo(p.url, p.title, share: true),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: cuteInput('搜索片库，如：大雄兔 / 海洋'),
                      onSubmitted: (_) => _search(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CuteButton(
                    onPressed: _searching ? null : _search,
                    icon: 'movie',
                    child: Text(_searching ? '搜索中' : '搜片'),
                  ),
                ],
              ),
            ),
            if (_searchHint.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_searchHint,
                      style: TextStyle(color: _subInk, fontSize: 11)),
                ),
              ),
            if (_searchResults.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final p in _searchResults)
                      Padding(
                        padding: const EdgeInsets.only(right: 8, top: 6),
                        child: ActionChip(
                          label: Text(p.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          backgroundColor: _yellowSoft,
                          side: const BorderSide(color: Colors.white, width: 2),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999)),
                          labelStyle: TextStyle(
                              color: _ink, fontWeight: FontWeight.w800),
                          onPressed: () => _playSearchResult(p),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _urlCtrl,
                      decoration: cuteInput('粘贴 mp4 / m3u8 视频直链，同步给对方'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CuteButton(
                    onPressed: () {
                      final url = _urlCtrl.text.trim();
                      if (url.startsWith('http')) {
                        _loadVideo(url, '自定义片子', share: true);
                      }
                    },
                    icon: 'play',
                    child: const Text('播放并同步'),
                  ),
                ],
              ),
            ),
            // 聊天
            Expanded(
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [BoxShadow(color: _pink.withValues(alpha: 0.18), blurRadius: 26, offset: const Offset(0, 12))],
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: _chats.isEmpty
                          ? Center(
                              child: Text('边看边聊，消息会变成弹幕飞过画面',
                                  style: TextStyle(color: _subInk)))
                          : ListView.builder(
                              controller: _chatScroll,
                              itemCount: _chats.length,
                              itemBuilder: (_, i) {
                                final c = _chats[i];
                                if (c.name == '系统') {
                                  return Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 4),
                                    child: Text(c.text,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            color: _subInk, fontSize: 11)),
                                  );
                                }
                                return Align(
                                  alignment: c.mine
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    constraints:
                                        const BoxConstraints(maxWidth: 280),
                                    decoration: BoxDecoration(
                                      gradient: c.mine
                                          ? LinearGradient(colors: [cutePink2, _pink])
                                          : null,
                                      color: c.mine ? null : _yellowSoft,
                                      borderRadius: BorderRadius.only(
                                        topLeft: const Radius.circular(22),
                                        topRight: const Radius.circular(22),
                                        bottomLeft: Radius.circular(c.mine ? 22 : 7),
                                        bottomRight: Radius.circular(c.mine ? 7 : 22)),
                                      border: Border.all(color: Colors.white, width: 2),
                                    ),
                                    child: Text(
                                      '${c.name}：${c.text}',
                                      style: TextStyle(
                                          color:
                                              c.mine ? Colors.white : _ink),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _chatCtrl,
                            decoration: cuteInput('发条弹幕吐槽一下…'),
                            onSubmitted: (_) => _sendChat(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        CuteButton(
                          onPressed: _sendChat,
                          icon: 'send',
                          child: const Text('发送'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                '说明：绑定后自动配对，同步走公开服务器，情侣码别告诉外人；预置片走国内 CDN，爱优腾等平台页面链接放不了，可粘贴 mp4 / m3u8 直链。',
                style: TextStyle(color: _subInk, fontSize: 11),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}
