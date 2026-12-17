// 一起看片 — 真同步播放
// 同步通道: 公开 MQTT 服务器 broker-cn.emqx.io (EMQX 官方公共 broker),
//           MQTT 3.1.1 over WSS, 房间码即 topic 后缀, 无需自建后端。
// 视频: video_player (BSD-3) 播放 mp4 / m3u8 直链; 预置为 Blender 开源电影直链。
// 绑定情侣码后自动配对 (房间=情侣码, 不用再输): 选片/搜片分享、
// 播放/暂停/拖进度同步、弹幕与聊天同步。资源搜索走 archive.org 公开接口。
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'sticker.dart';

const _cream = Color(0xFFFFF6F8);
const _ink = cuteInk;
const _subInk = cuteSub;
const _pink = cutePink;
const _pinkSoft = cutePinkSoft;
const _green = Color(0xFF2F9E63);
const _yellowSoft = Color(0xFFFFF7E3);

// ---------- 极简 MQTT 3.1.1 客户端 (QoS 0, over WebSocket) ----------

class _Mqtt {
  _Mqtt({required this.onMessage, required this.onStatus});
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

  void connect(String room, String clientId) {
    close();
    _topic = 'xfk-couple-watch/$room';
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
    final vh = [..._encStr('MQTT'), 4, 2, 0, 60]; // v3.1.1, clean session, keepalive 60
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
      // CONNACK -> SUBSCRIBE
      _ch?.sink.add(_packet(0x82, [0, 1, ..._encStr(_topic), 0]));
      onStatus(true);
    } else if (type & 0xF0 == 0x30) {
      // PUBLISH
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

// ---------- 一起看片页面 ----------

class _Preset {
  const _Preset(this.title, this.url);
  final String title;
  final String url;
}

const _presets = [
  _Preset('大雄兔 Big Buck Bunny',
      'https://archive.org/download/BigBuckBunny_124/Content/big_buck_bunny_720p_surround.mp4'),
  _Preset('辛特尔 Sintel',
      'https://archive.org/download/Sintel/sintel-2048-surround.mp4'),
  _Preset('大象之梦 Elephants Dream',
      'https://archive.org/download/ElephantsDream/ed_1024.mp4'),
  _Preset('钢铁之泪 Tears of Steel',
      'https://archive.org/download/Tears-of-Steel/tears_of_steel_720p.mp4'),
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
  int _lastRemoteApply = 0;

  @override
  void initState() {
    super.initState();
    _joinRoom();
    _loadVideo(_presets.first.url, _presets.first.title, share: false);
    _heartbeat = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_connected) _sendState();
    });
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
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
      _partnerOnline = false;
    });
    _mqtt?.close();
    _mqtt = _Mqtt(onMessage: _onRemote, onStatus: (ok) {
      if (!mounted) return;
      setState(() => _connected = ok);
      if (ok) {
        _mqtt?.publish({'type': 'hello', 'from': _myId, 'name': widget.me});
        _sysChat('已按情侣码自动配对，${widget.ta} 打开一起看片就会进同一房间');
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
    final needSeek = type != 'state' ? drift > 1200 : drift > 3000;
    final needPlayPause = vc.value.isPlaying != playing;
    if (!needSeek && !needPlayPause) return;
    if (type == 'state' && now - _lastRemoteApply < 4000) return;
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
        _mqtt?.publish(
            {..._base('video'), 'url': url, 'title': title});
        _sysChat('你选了《$title》，已同步给对方');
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
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _searchHint = '正在搜「$q」…';
      _searchResults = [];
    });
    try {
      final uri = Uri.https('archive.org', '/advancedsearch.php', {
        'q': 'title:($q) AND mediatype:(movies)',
        'fl[]': ['identifier', 'title'],
        'rows': '12',
        'output': 'json',
      });
      final r = await http.get(uri).timeout(const Duration(seconds: 15));
      final docs = (jsonDecode(r.body)['response']?['docs'] as List?) ?? [];
      final results = <_Preset>[];
      for (final d in docs) {
        final id = d['identifier'] as String? ?? '';
        final title = d['title'] as String? ?? id;
        if (id.isNotEmpty) results.add(_Preset(title, 'archive:$id'));
      }
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchResults = results;
        _searchHint = results.isEmpty
            ? '没搜到可播资源，换个片名试试，或粘贴 mp4/m3u8 直链'
            : '点一部就同步播放给对方';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchHint = '搜索失败，检查网络后重试';
      });
    }
  }

  Future<void> _playSearchResult(_Preset p) async {
    if (!p.url.startsWith('archive:')) {
      _loadVideo(p.url, p.title, share: true);
      return;
    }
    final id = p.url.substring('archive:'.length);
    setState(() => _searchHint = '正在找《${p.title}》的可播文件…');
    try {
      final r = await http
          .get(Uri.https('archive.org', '/metadata/$id'))
          .timeout(const Duration(seconds: 15));
      final files = (jsonDecode(r.body)['files'] as List?) ?? [];
      Map? best;
      for (final f in files) {
        final name = (f['name'] as String? ?? '').toLowerCase();
        if (!name.endsWith('.mp4')) continue;
        final size = int.tryParse('${f['size'] ?? 0}') ?? 0;
        if (best == null ||
            (size > 0 && size < (int.tryParse('${best['size'] ?? 0}') ?? 1 << 62))) {
          best = f;
        }
      }
      if (best == null) {
        if (mounted) setState(() => _searchHint = '这部没有可直接播放的 mp4，换一部');
        return;
      }
      final url =
          'https://archive.org/download/$id/${Uri.encodeComponent(best['name'] as String)}';
      await _loadVideo(url, p.title, share: true);
    } catch (_) {
      if (mounted) setState(() => _searchHint = '取片失败，检查网络后重试');
    }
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
        title: const Row(children: [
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
                        style: const TextStyle(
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
                  color: _connected ? const Color(0xFFE9F9EF) : const Color(0xFFFFE9F0),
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
                          : '正在连接同步服务器…',
                      style: const TextStyle(color: _subInk, fontSize: 12),
                    ),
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
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft, end: Alignment.bottomRight,
                            colors: [Color(0xFF3A2B4D), Color(0xFF7A4A6E), Color(0xFFC96F8E)]),
                        ),
                      ),
                      if (ready) VideoPlayer(vc),
                      if (_loading)
                        const Center(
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
                                  style: const TextStyle(
                                      color: Color(0xFF8A5570), fontSize: 13, fontWeight: FontWeight.w800)),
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
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, color: _ink)),
                      ),
                      Text('${_fmt(pos)} / ${_fmt(dur)}',
                          style:
                              const TextStyle(color: _subInk, fontSize: 12)),
                    ],
                  ),
                  Slider(
                    value: sliderVal.clamp(0, 1),
                    activeColor: _pink, inactiveColor: const Color(0xFFFFE1EA), thumbColor: Colors.white,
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
                      const Text('任一方操作都会同步给对方',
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
                            color: _curUrl == p.url ? const Color(0xFFF06A93) : _ink,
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
                      decoration: cuteInput('搜索网络影视资源，如：大雄兔 / Sintel'),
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
                      style: const TextStyle(color: _subInk, fontSize: 11)),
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
                          labelStyle: const TextStyle(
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
                          ? const Center(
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
                                        style: const TextStyle(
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
                                          ? const LinearGradient(colors: [Color(0xFFFF9EB8), _pink])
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
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                '说明：绑定后自动配对，同步走公开服务器，情侣码别告诉外人；搜片来自 archive.org 公开影视库，爱优腾等平台页面链接放不了，可粘贴 mp4 / m3u8 直链。',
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
