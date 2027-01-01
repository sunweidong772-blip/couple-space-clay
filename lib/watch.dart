// 一起看片 — 真同步播放
// 同步通道: 自有服务器通道 (Supabase 数据库 + 实时广播, 与双人同步
//           同一条), 不再走公开 MQTT 服务器 (部分网络连不上)。
// 视频: video_player (BSD-3) 播放 mp4 / m3u8 直链; 预置走国内可达 CDN
// (阿里云 alicdn / jsDelivr gcore 节点), 旧版 archive.org 国内打不开。
// 绑定情侣码后自动配对 (房间=情侣码, 不用再输): 选片/搜片分享、
// 播放/暂停/拖进度同步、弹幕 (watch_danmaku) 与按住说话
// (watch_voice, 文字转语音播报, 非录音) 同步。片库为国内可达预置片单。
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'sticker.dart';
import 'sync.dart';

Color get _cream => AimelyPalette.bg;
Color get _ink => cuteInk;
Color get _subInk => cuteSub;
Color get _pink => cutePink;
Color get _pinkSoft => cutePinkSoft;
Color get _yellowSoft => cuteYellowSoft;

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
  const _Chat(this.name, this.text, this.mine, {this.voice = false});
  final String name;
  final String text;
  final bool mine;
  final bool voice; // 文字转语音播报消息, 气泡带话筒标记
}

class _Danmaku {
  _Danmaku(this.text, this.lane, this.id,
      {required this.mine, required this.voice, required this.duration});
  final String text;
  final int lane;
  final int id;
  final bool mine; // 自己粉色 / 对方奶黄, 一眼分清谁发的
  final bool voice;
  final Duration duration;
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

  bool _connected = false;
  bool _partnerOnline = false;
  DateTime? _partnerSeen;

  VideoPlayerController? _vc;
  String _curUrl = '';
  String _curTitle = '';
  bool _loading = false;
  String? _loadError;
  bool _dragging = false;
  bool _fullscreen = false; // 全屏观看: 同页切换, 同一控制器, 同步/弹幕不断
  bool _fsControls = true; // 全屏控制栏显隐: 无操作自动隐藏, 点屏幕唤出
  bool _fsLocked = false; // 全屏锁定: 锁定后禁用全部控制, 只留解锁按钮
  Timer? _fsHideTimer;
  double _dragValue = 0;
  int _lastSecond = -1;
  bool _lastPlaying = false;

  final List<_Chat> _chats = [];
  final List<_Danmaku> _danmaku = [];
  int _dmSeq = 0;
  static const _dmLanes = 5; // 弹幕轨道数
  static const _dmMaxOnScreen = 12; // 同屏上限, 超了顶掉最旧的
  // 已收到的弹幕/语音消息 id, QoS1 重投或重连补发时防重复飘/重复播报
  final Set<String> _seenMids = {};
  int _msgSeq = 0;
  // 按住说话 (文字转语音): 按下记时刻, 松开才发送, 不是录音
  bool _voiceHolding = false;
  int _voiceDownAt = 0;
  String _inputHint = '';
  // 对方语音播报走原生 TTS 通道; 原生未就绪/不支持时静默降级为文字弹幕
  static const _deviceChannel =
      MethodChannel('com.xiaofangkuai.couple_space/device');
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
    if (_fullscreen) {
      // 退出页面时恢复竖屏与系统栏, 不把横屏带到其他页面
      SystemChrome.setPreferredOrientations(
          const [DeviceOrientation.portraitUp]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _heartbeat?.cancel();
    _reconnect?.cancel();
    _fsHideTimer?.cancel();
    if (identical(SyncService.watchHandler, _onRemote)) {
      SyncService.watchHandler = null;
    }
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

  void _publishWatch(Map<String, dynamic> msg) {
    // 状态心跳走 watch_state (服务端只留最新), 控制/弹幕走 watch_event 不丢
    SyncService.I.publishOwnOnly({
      'type': msg['type'] == 'state' ? 'watch_state' : 'watch_event',
      'watch': msg,
    });
  }

  void _joinRoom() {
    final room = widget.defaultRoom.trim();
    SyncService.watchHandler = _onRemote;
    setState(() {
      _connected = room.isNotEmpty && SyncService.I.active;
      _partnerOnline = false;
    });
    if (!_connected) {
      _sysChat('还没绑定另一半，绑定后一起看片走你们自己的同步通道自动配对');
      return;
    }
    _publishWatch({'type': 'hello', 'from': _myId, 'name': widget.me});
    _sysChat('已按情侣码自动配对（自有同步通道），${widget.ta} 打开一起看片就会进同一房间');
  }

  Map<String, dynamic> _base(String type) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return {
      'type': type,
      'from': _myId,
      'name': widget.me,
      'ts': ts,
      // 每条消息唯一 id: 弹幕/语音靠它防重复 (QoS1 重投、重连补发)
      'mid': '$_myId-$ts-${_msgSeq++}',
    };
  }

  /// 记录消息 id, 返回 true 表示已处理过 (重复投递, 应丢弃)
  bool _alreadySeen(String key) {
    if (key.isEmpty) return false;
    final seen = !_seenMids.add(key);
    if (_seenMids.length > 200) _seenMids.remove(_seenMids.first);
    return seen;
  }

  void _sendState() {
    final vc = _vc;
    _publishWatch({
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
    _publishWatch({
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
    // 弹幕/语音按 mid 去重 (旧版 chat 无 mid 时退回 from|ts|text)
    if (const {'watch_danmaku', 'watch_voice', 'chat'}.contains(type)) {
      final mid = m['mid'] as String? ?? '';
      final key = mid.isNotEmpty
          ? mid
          : '${m['from']}|$type|${m['ts']}|${m['text']}';
      if (_alreadySeen(key)) return;
    }
    switch (type) {
      case 'hello':
        _sysChat('$name 进入了房间');
        _sendState();
        break;
      case 'watch_danmaku':
      case 'chat': // 兼容旧版本对方发的聊天弹幕
        final text = (m['text'] as String? ?? '').trim();
        if (text.isNotEmpty) {
          _addChat(_Chat(name, text, false));
          _fireDanmaku(text, mine: false);
        }
        break;
      case 'watch_voice':
        final text = (m['text'] as String? ?? '').trim();
        if (text.isNotEmpty) {
          _addChat(_Chat(name, text, false, voice: true));
          _fireDanmaku(text, mine: false, voice: true);
          // 文字转语音播报; 原生 TTS 未就绪时静默降级, 上面的文字弹幕照常显示
          unawaited(_speak(text));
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
        _publishWatch(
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

  // ----- 全屏观看 -----
  // 同页全屏: 不换控制器、不重载视频, 播放进度与同步心跳保持不变;
  // 进入横屏+沉浸式隐藏系统栏, 退出恢复竖屏。返回键先退全屏。
  void _fsShowControls() {
    if (!_fullscreen || _fsLocked) return;
    if (!_fsControls) setState(() => _fsControls = true);
    _fsHideTimer?.cancel();
    _fsHideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _fullscreen && !_fsLocked && !_dragging) {
        setState(() => _fsControls = false);
      }
    });
  }

  Future<void> _enterFullscreen() async {
    if (_fullscreen) return;
    setState(() {
      _fullscreen = true;
      _fsControls = true;
      _fsLocked = false;
    });
    _fsShowControls();
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _exitFullscreen() async {
    if (!_fullscreen || _fsLocked) return;
    _fsHideTimer?.cancel();
    setState(() {
      _fullscreen = false;
      _fsControls = true;
      _fsLocked = false;
    });
    await SystemChrome.setPreferredOrientations(
        const [DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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

  void _fireDanmaku(String text, {required bool mine, bool voice = false}) {
    if (!mounted || text.isEmpty) return;
    // 选当前最空的轨道, 避免弹幕叠在同一行互相遮挡
    var lane = 0;
    var laneCount = 1 << 30;
    for (var i = 0; i < _dmLanes; i++) {
      final n = _danmaku.where((d) => d.lane == i).length;
      if (n < laneCount) {
        laneCount = n;
        lane = i;
      }
    }
    // 长弹幕飘久一点, 保证读得完
    final secs = (5 + text.runes.length * 0.08).clamp(5, 9).toDouble();
    final dm = _Danmaku(text, lane, _dmSeq++,
        mine: mine,
        voice: voice,
        duration: Duration(milliseconds: (secs * 1000).round()));
    setState(() {
      // 同屏上限: 超了顶掉最旧的, 防刷屏把画面糊满
      while (_danmaku.length >= _dmMaxOnScreen) {
        _danmaku.removeAt(0);
      }
      _danmaku.add(dm);
    });
    Timer(dm.duration + const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _danmaku.removeWhere((d) => d.id == dm.id));
    });
  }

  /// 原生 TTS 播报对方的语音消息。通道未实现/播报失败/超时都静默降级,
  /// 调用方已先把文字弹幕和气泡显示出来, 不会假装播报成功。
  Future<void> _speak(String text) async {
    try {
      await _deviceChannel
          .invokeMethod<bool>('speak', {'text': text})
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  void _setInputHint(String hint) {
    if (mounted) setState(() => _inputHint = hint);
  }

  /// 发送前检查: 没连上同步服务器就不假装发出, 文字留在输入框可重发
  bool _canSend(String text, int maxRunes, String label) {
    if (text.isEmpty) {
      _setInputHint('先在输入框打字，再发送$label');
      return false;
    }
    if (text.runes.length > maxRunes) {
      _setInputHint('$label最多 $maxRunes 字，缩短一点再发');
      return false;
    }
    if (!_connected) {
      _setInputHint('还没绑定另一半，这条没发出去，文字还留在输入框里');
      return false;
    }
    return true;
  }

  void _afterSend() {
    _setInputHint(_partnerOnline
        ? ''
        : '已发出，但 ${widget.ta} 还没进房间，这条可能看不到');
  }

  void _sendDanmaku() {
    final text = _chatCtrl.text.trim();
    if (!_canSend(text, 60, '弹幕')) return;
    _chatCtrl.clear();
    final msg = {..._base('watch_danmaku'), 'text': text};
    _alreadySeen(msg['mid'] as String);
    _publishWatch(msg);
    _addChat(_Chat(widget.me, text, true));
    _fireDanmaku(text, mine: true);
    _afterSend();
  }

  // ----- 按住说话 (文字转语音, 非录音) -----

  void _voiceDown() {
    setState(() {
      _voiceHolding = true;
      _voiceDownAt = DateTime.now().millisecondsSinceEpoch;
      _inputHint = _chatCtrl.text.trim().isEmpty
          ? '先在输入框打字，再按住这个按钮，松开后对方手机会语音播报（文字转语音，不是录音）'
          : '松开就会把这段文字发给 ${widget.ta} 语音播报（文字转语音，不是录音）';
    });
  }

  void _voiceUp() {
    final heldMs = DateTime.now().millisecondsSinceEpoch - _voiceDownAt;
    setState(() => _voiceHolding = false);
    if (heldMs < 350) {
      _setInputHint('按住一会儿再松开，才会发送语音播报');
      return;
    }
    _sendVoice();
  }

  void _voiceCancel() {
    if (_voiceHolding) setState(() => _voiceHolding = false);
  }

  void _sendVoice() {
    final text = _chatCtrl.text.trim();
    if (!_canSend(text, 120, '语音播报')) return;
    _chatCtrl.clear();
    final msg = {..._base('watch_voice'), 'text': text};
    _alreadySeen(msg['mid'] as String);
    _publishWatch(msg);
    _addChat(_Chat(widget.me, text, true, voice: true));
    _fireDanmaku(text, mine: true, voice: true);
    _afterSend();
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

  /// 单条弹幕: 按实测文字宽度从画面右外飘到左外, 整条完整进出
  Widget _danmakuBubble(_Danmaku dm, double screenWidth) {
    final style = TextStyle(
        color: dm.mine ? Colors.white : _ink,
        fontSize: 13,
        fontWeight: FontWeight.w800);
    final painter = TextPainter(
      text: TextSpan(text: dm.text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final bubbleWidth = painter.width + (dm.voice ? 46 : 22);
    return Positioned(
      top: 10.0 + dm.lane * 28,
      left: 0,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(dm.id),
        tween: Tween(begin: screenWidth + 8, end: -bubbleWidth - 8),
        duration: dm.duration,
        builder: (_, dx, child) =>
            Transform.translate(offset: Offset(dx, 0), child: child),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
          decoration: BoxDecoration(
            gradient: dm.mine
                ? LinearGradient(colors: [cutePink2, _pink])
                : null,
            color: dm.mine ? null : _yellowSoft.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white, width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dm.voice) ...[
                const StickerIcon('mic', size: 18, bare: true),
                const SizedBox(width: 4),
              ],
              Text(dm.text, maxLines: 1, style: style),
            ],
          ),
        ),
      ),
    );
  }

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
    if (_fullscreen) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _exitFullscreen();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: ready && vc!.value.aspectRatio > 0
                      ? vc!.value.aspectRatio
                      : 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(color: Colors.black),
                      if (ready) VideoPlayer(vc),
                      if (_loading)
                        Center(
                            child:
                                CircularProgressIndicator(color: _pink)),
                      if (_loadError != null)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(_loadError!,
                                textAlign: TextAlign.center,
                                style:
                                    const TextStyle(color: Colors.white)),
                          ),
                        ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: LayoutBuilder(
                            builder: (_, box) => Stack(
                              children: [
                                for (final dm in _danmaku)
                                  _danmakuBubble(dm, box.maxWidth),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (ready && !vc!.value.isPlaying && !_loading && _fsControls && !_fsLocked)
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
              // 点屏幕唤出/隐藏控制栏 (锁定中只唤出解锁按钮)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {
                    if (_fsLocked) {
                      setState(() => _fsControls = !_fsControls);
                    } else if (_fsControls) {
                      _fsHideTimer?.cancel();
                      setState(() => _fsControls = false);
                    } else {
                      _fsShowControls();
                    }
                  },
                ),
              ),
              // 锁定按钮: 锁定后只显示解锁, 其余控制全部禁用防误触
              if (_fsControls)
                Positioned(
                  left: 12,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: IconButton(
                      tooltip: _fsLocked ? '解锁' : '锁定屏幕',
                      onPressed: () => setState(() {
                        _fsLocked = !_fsLocked;
                        _fsControls = true;
                        if (!_fsLocked) _fsShowControls();
                      }),
                      icon: Icon(
                          _fsLocked ? Icons.lock : Icons.lock_open,
                          color: Colors.white, size: 26),
                    ),
                  ),
                ),
              // 顶部: 片名 + 对方状态 + 退出全屏
              if (_fsControls && !_fsLocked)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 18),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x99000000), Colors.transparent],
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _partnerOnline
                              ? '$_curTitle · ${widget.ta} 也在看'
                              : _curTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        tooltip: '退出全屏',
                        onPressed: _exitFullscreen,
                        icon: const Icon(Icons.fullscreen_exit,
                            color: Colors.white, size: 28),
                      ),
                    ],
                  ),
                ),
              ),
              // 底部控制条: 与竖屏同一套操作, 全部同步给对方
              if (_fsControls && !_fsLocked)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0x99000000), Colors.transparent],
                    ),
                  ),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: ready ? () => _seekBy(-10) : null,
                        child: const StickerIcon('back', size: 44),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: ready ? _togglePlay : null,
                        child: StickerIcon(
                            ready && vc!.value.isPlaying
                                ? 'pause'
                                : 'play',
                            size: 58),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: ready ? () => _seekBy(10) : null,
                        child: const StickerIcon('fwd', size: 44),
                      ),
                      const SizedBox(width: 8),
                      Text(_fmt(pos),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: sliderVal.clamp(0, 1),
                          activeColor: _pink,
                          inactiveColor: Colors.white38,
                          thumbColor: Colors.white,
                          onChanged: ready
                              ? (v) {
                                  _fsShowControls();
                                  setState(() {
                                    _dragging = true;
                                    _dragValue = v;
                                  });
                                }
                              : null,
                          onChangeEnd: ready
                              ? (v) async {
                                  setState(() => _dragging = false);
                                  await vc!.seekTo(Duration(
                                      milliseconds:
                                          (v * dur.inMilliseconds)
                                              .round()));
                                  _publishControl('seek');
                                }
                              : null,
                        ),
                      ),
                      Text(_fmt(dur),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                      IconButton(
                        tooltip: '退出全屏',
                        onPressed: _exitFullscreen,
                        icon: const Icon(Icons.fullscreen_exit,
                            color: Colors.white, size: 26),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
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
                          : '还没绑定另一半，绑定后自动配对',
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
                      // 弹幕层: 从右向左飘过整个画面, 自己粉色 / 对方奶黄,
                      // 语音播报的带话筒标记; 不拦截播放器点击
                      Positioned.fill(
                        child: IgnorePointer(
                          child: LayoutBuilder(
                            builder: (_, box) => Stack(
                              children: [
                                for (final dm in _danmaku)
                                  _danmakuBubble(dm, box.maxWidth),
                              ],
                            ),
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
                      // 全屏按钮: 横屏全屏观看, 同步进度不变
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Material(
                          color: const Color(0x66000000),
                          shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: '全屏观看',
                            onPressed: ready ? _enterFullscreen : null,
                            icon: const Icon(Icons.fullscreen,
                                color: Colors.white, size: 26),
                          ),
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
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: '全屏观看',
                        onPressed: ready ? _enterFullscreen : null,
                        icon: Icon(Icons.fullscreen, color: _pink, size: 28),
                      ),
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
                              child: Text('边看边聊：弹幕会飞过画面，按住说话能让对方手机语音播报',
                                  textAlign: TextAlign.center,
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
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (c.voice) ...[
                                          const StickerIcon('mic',
                                              size: 22, bare: true),
                                          const SizedBox(width: 4),
                                        ],
                                        Flexible(
                                          child: Text(
                                            c.voice
                                                ? '${c.name} 的语音播报：${c.text}'
                                                : '${c.name}：${c.text}',
                                            style: TextStyle(
                                                color: c.mine
                                                    ? Colors.white
                                                    : _ink),
                                          ),
                                        ),
                                      ],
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
                            decoration:
                                cuteInput('发条弹幕，或打字后按住说话…'),
                            onSubmitted: (_) => _sendDanmaku(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // 按住说话: 文字转语音播报对方, 不是录音 (UI 明示)
                        Semantics(
                          button: true,
                          label: '按住说话，松开后把输入的文字发给对方语音播报',
                          child: GestureDetector(
                            onTapDown: (_) => _voiceDown(),
                            onTapUp: (_) => _voiceUp(),
                            onTapCancel: _voiceCancel,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                gradient: _voiceHolding
                                    ? LinearGradient(
                                        colors: [cutePink2, _pink])
                                    : null,
                                color: _voiceHolding ? null : cuteBlueSoft,
                                borderRadius: BorderRadius.circular(999),
                                border:
                                    Border.all(color: Colors.white, width: 2),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const StickerIcon('mic',
                                      size: 24, bare: true),
                                  const SizedBox(width: 4),
                                  Text(_voiceHolding ? '松开发送' : '按住说话',
                                      style: TextStyle(
                                          color:
                                              _voiceHolding ? Colors.white : _ink,
                                          fontWeight: FontWeight.w800)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        CuteButton(
                          onPressed: _sendDanmaku,
                          icon: 'send',
                          child: const Text('弹幕'),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _inputHint.isNotEmpty
                              ? _inputHint
                              : '点「弹幕」飘过对方画面（自己粉色、对方奶黄）；按住说话是把打好的文字发给对方语音播报，不是录音。',
                          style: TextStyle(
                              color: _inputHint.isNotEmpty
                                  ? _pink
                                  : _subInk,
                              fontSize: 11),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                '说明：绑定后自动配对，同步走 Aimely 自有服务器通道，不经公开服务器；预置片走国内 CDN，爱优腾等平台页面链接放不了，可粘贴 mp4 / m3u8 直链。语音为文字转语音播报，对方手机不支持播报时只显示文字弹幕。',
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
