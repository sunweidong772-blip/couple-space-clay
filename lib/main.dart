// 情侣空间 — 公开使用的双人空间 App
// UI: 手绘贴纸风全局 (粗描边贴纸图标+奶油粉卡片+胶囊导航, 见 sticker.dart)
//     字体 站酷快乐体 ZCOOL KuaiLe (OFL); 底层组件曾用 clay_ui/Hux, 现已全局换贴纸风
// 功能: 定位轨迹 / 自动报备 / 在线点菜 / 心动日常 / 纪念日 / 锁屏状态 /
//       一键锁机 / 实时截屏 / 实时语音 / 一起看片 / 紧急联系 / 双人绑定
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:android_intent_plus/android_intent.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:geolocator/geolocator.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'sticker.dart';
import 'sync.dart';
import 'watch.dart';

final navKey = GlobalKey<NavigatorState>();

const cream = Color(0xFFFFF6F8);
const ink = cuteInk;
const subInk = cuteSub;
const pink = cutePink2;
const pinkSoft = Color(0xFFFFE3EC);
const yellowSoft = Color(0xFFFFF0C9);
const yellow = Color(0xFFF0A13C);
const purpleSoft = Color(0xFFE9E4FF);
const purple = Color(0xFF8B7BD8);
const greenSoft = Color(0xFFDFF5E9);
const green = Color(0xFF3FA97C);
const blueSoft = Color(0xFFDEEEFF);
const blue = Color(0xFF4A90D9);

void main() => runApp(const CoupleApp());

class CoupleApp extends StatelessWidget {
  const CoupleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '情侣空间',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: cream,
        fontFamily: 'ZCOOLKuaiLe',
        fontFamilyFallback: const ['NotoSansSC'],
        colorScheme: ColorScheme.fromSeed(seedColor: pink, surface: cream),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: ink, fontSize: 15),
          bodyLarge: TextStyle(color: ink),
        ),
        sliderTheme: const SliderThemeData(
          activeTrackColor: cutePink, thumbColor: Colors.white,
          inactiveTrackColor: Color(0xFFFFE1EA), trackHeight: 9),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: ink, behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
      ),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => DefaultTextStyle.merge(
        style: const TextStyle(
          fontFamily: 'ZCOOLKuaiLe',
          fontFamilyFallback: ['NotoSansSC'],
          color: ink,
        ),
        child: child!,
      ),
      navigatorKey: navKey,
      home: const Shell(),
    );
  }
}

/// 全局状态（本地持久化；双人同步需接后端，见「我的」页说明）
class Store extends ChangeNotifier {
  Store._();
  static final Store I = Store._();

  // 公开版空状态: 不预置任何人的名字/日期, 新用户自己填
  String me = '';
  String ta = '';
  DateTime? startDay;
  bool loaded = false;
  String get displayMe => me.isEmpty ? '我' : me;
  String get displayTa => ta.isEmpty ? '另一半' : ta;
  bool get hasStartDay => startDay != null;
  // 配对码: myCode 随机生成发给另一半; coupleCode 是绑定后双方共用的频道码
  String myCode = '';
  String coupleCode = '';
  bool get bound => coupleCode.isNotEmpty;
  String get syncCode => bound ? coupleCode : myCode;
  String partnerPhone = '';
  // 对方同步过来的真实状态 (绑定+对方开着 App 时更新)
  String partnerWifi = '';
  int? partnerBattery;
  bool partnerCharging = false;
  double? partnerLat, partnerLng, myLat, myLng;
  String myWifi = '';
  bool partnerOnline = false;
  bool syncConnected = false;
  final List<ChatItem> timeline = [];

  String get partnerWifiLabel =>
      partnerWifi.isNotEmpty ? partnerWifi : (bound ? '等待对方同步' : '绑定后显示');
  double? get distanceKm {
    if (myLat == null || partnerLat == null) return null;
    return Geolocator.distanceBetween(myLat!, myLng!, partnerLat!, partnerLng!) / 1000;
  }
  final Map<String, bool> toggles = {
    '定位共享': false,
    '自动报备': false,
    'App 使用记录': false,
    '屏幕共享': false,
    '纪念日每天提醒': false,
    '开屏显示天数': false,
  };
  final Set<String> checked = {};
  final List<String> messages = [];
  String? todayDish;
  final Map<String, int> votes = {};

  int get days =>
      startDay == null ? 0 : DateTime.now().difference(startDay!).inDays + 1;
  int get to100 => days == 0 ? 0 : ((days ~/ 100) + 1) * 100 - days;
  int? get toAnniversary {
    if (startDay == null) return null;
    final now = DateTime.now();
    var next = DateTime(now.year, startDay!.month, startDay!.day);
    if (!next.isAfter(DateTime(now.year, now.month, now.day))) {
      next = DateTime(now.year + 1, startDay!.month, startDay!.day);
    }
    return next.difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  static String _randomCode() =>
      (100000 + Random.secure().nextInt(900000)).toString();

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    // 旧演示版预置了名字/清单等假数据, 公开版首次启动清掉, 从空状态开始
    if (!(p.getBool('publicEmptyV1') ?? false)) {
      for (final k in ['me', 'ta', 'startDay', 'checked', 'dish', 'timeline']) {
        await p.remove(k);
      }
      await p.setBool('publicEmptyV1', true);
    }
    me = p.getString('me') ?? '';
    ta = p.getString('ta') ?? '';
    final sd = p.getString('startDay');
    startDay = sd == null ? null : DateTime.tryParse(sd);
    try {
      final raw = p.getString('timeline');
      if (raw != null) {
        timeline
          ..clear()
          ..addAll((jsonDecode(raw) as List)
              .map((e) => ChatItem.fromJson(e as Map<String, dynamic>)));
      }
    } catch (_) {}
    myCode = p.getString('myCode') ?? '';
    if (myCode.isEmpty) {
      myCode = _randomCode();
      await p.setString('myCode', myCode);
    }
    coupleCode = p.getString('coupleCode') ?? '';
    partnerPhone = p.getString('partnerPhone') ?? '';
    checked.addAll(p.getStringList('checked') ?? []);
    todayDish = p.getString('dish');
    for (final k in toggles.keys.toList()) {
      toggles[k] = p.getBool('tg_$k') ?? toggles[k]!;
    }
    loaded = true;
    notifyListeners();
    _startSync();
    refreshMyStatus(report: true);
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('me', me);
    await p.setString('ta', ta);
    if (startDay != null) {
      await p.setString('startDay', startDay!.toIso8601String());
    } else {
      await p.remove('startDay');
    }
    await p.setString(
        'timeline', jsonEncode(timeline.map((e) => e.toJson()).toList()));
    await p.setString('myCode', myCode);
    await p.setString('coupleCode', coupleCode);
    await p.setString('partnerPhone', partnerPhone);
    await p.setStringList('checked', checked.toList());
    if (todayDish != null) await p.setString('dish', todayDish!);
    for (final e in toggles.entries) {
      await p.setBool('tg_${e.key}', e.value);
    }
  }

  void regenerateMyCode() => update(() => myCode = _randomCode());

  /// 我生成码发给 Ta: 用我的码作共用频道, 等 Ta 输入同一码进来
  void bindWithMyCode() {
    update(() => coupleCode = myCode);
    _startSync();
    refreshMyStatus(report: true);
  }

  /// 输入 Ta 发来的 6 位配对码绑定
  bool bindWithCode(String code) {
    final c = code.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(c)) return false;
    update(() => coupleCode = c);
    _startSync();
    refreshMyStatus(report: true);
    return true;
  }

  void unbind() {
    SyncService.I.stop();
    update(() {
      coupleCode = '';
      partnerOnline = false;
      partnerWifi = '';
      partnerBattery = null;
      partnerCharging = false;
      partnerLat = null;
      partnerLng = null;
      timeline.clear();
    });
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// 真聊天: 本地显示 + 经情侣码频道发给对方, 没有自动回复
  void sendChat(String text) {
    final t = text.trim();
    if (t.isEmpty || !bound) return;
    timeline.add(ChatItem(t, mine: true, time: _hhmm(DateTime.now())));
    notifyListeners();
    save();
    SyncService.I.publishChat(t);
  }

  void _startSync() {
    if (!bound) return;
    SyncService.I.statusProvider = () => {
          'wifi': myWifi,
          'battery': _myBattery,
          'charging': _myCharging,
          'lat': myLat,
          'lng': myLng,
        };
    SyncService.I.onConn = (ok) {
      syncConnected = ok;
      notifyListeners();
    };
    SyncService.I.onPartner = _onPartner;
    SyncService.I.start(coupleCode, displayMe);
  }

  int? _myBattery;
  bool _myCharging = false;

  void _onPartner(Map<String, dynamic> m) {
    partnerOnline = true;
    final name = (m['name'] as String?)?.trim() ?? '';
    if (name.isNotEmpty && name != ta) {
      ta = name;
      save();
    }
    final displayName = name.isEmpty ? displayTa : name;
    switch (m['type']) {
      case 'status':
      case 'hello':
        if (m['wifi'] is String && (m['wifi'] as String).isNotEmpty) {
          partnerWifi = m['wifi'] as String;
        }
        if (m['battery'] is num) partnerBattery = (m['battery'] as num).toInt();
        partnerCharging = m['charging'] == true;
        if (m['lat'] is num) partnerLat = (m['lat'] as num).toDouble();
        if (m['lng'] is num) partnerLng = (m['lng'] as num).toDouble();
        break;
      case 'report':
        final t = m['text'] as String? ?? '';
        if (t.isNotEmpty) {
          timeline.add(ChatItem(t,
              mine: false, time: _hhmm(DateTime.now()), isReport: true));
          save();
        }
        break;
      case 'chat':
        final t = m['text'] as String? ?? '';
        if (t.isNotEmpty) {
          timeline.add(
              ChatItem(t, mine: false, time: _hhmm(DateTime.now())));
          save();
        }
        break;
      case 'tool_request':
        _showToolRequest(displayName, m['tool'] as String? ?? '');
        break;
      case 'tool_reply':
        final ctx = navKey.currentContext;
        if (ctx != null) {
          toast(ctx,
              m['accepted'] == true ? '$displayName 已同意你的请求' : '$displayName 拒绝了你的请求');
        }
        break;
    }
    notifyListeners();
  }

  void _showToolRequest(String name, String tool) {
    final ctx = navKey.currentContext;
    if (ctx == null) return;
    const labels = {
      'lock': '一键锁机',
      'screenshot': '实时截屏',
      'voice': '实时语音',
    };
    showDialog<bool>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        title: Text('$name 请求${labels[tool] ?? tool}',
            style: const TextStyle(fontWeight: FontWeight.w900, color: ink)),
        content: const Text('同意后对方会收到确认。锁机/截屏还需在本机开启系统授权（授权中心里有入口）。',
            style: TextStyle(color: subInk, height: 1.5)),
        actions: [
          CuteButton(
            secondary: true,
            onPressed: () => Navigator.of(dctx).pop(false),
            child: const Text('拒绝'),
          ),
          CuteButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            child: const Text('同意'),
          ),
        ],
      ),
    ).then((ok) => SyncService.I.publishToolReply(tool, ok == true));
  }

  /// 采集本机真实状态: WiFi 名 / 电量 / 位置(已授权时), 同步给对方
  Future<void> refreshMyStatus({bool report = false}) async {
    try {
      final wifi = await NetworkInfo().getWifiName();
      final clean = (wifi ?? '').replaceAll('"', '').trim();
      if (clean.isNotEmpty && clean != '<unknown ssid>') {
        if (report && clean != myWifi && bound) {
          SyncService.I.publishReport('$displayMe 连接了 WiFi「$clean」');
        }
        myWifi = clean;
      }
    } catch (_) {}
    try {
      final b = Battery();
      _myBattery = await b.batteryLevel;
      _myCharging = (await b.batteryState) == BatteryState.charging;
    } catch (_) {}
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition(
            locationSettings:
                const LocationSettings(accuracy: LocationAccuracy.medium));
        myLat = pos.latitude;
        myLng = pos.longitude;
      }
    } catch (_) {}
    notifyListeners();
    if (bound) SyncService.I.publishStatus();
    if (report && bound) {
      SyncService.I.publishReport('$displayMe 打开了情侣空间');
    }
  }

  void update(VoidCallback fn) {
    fn();
    notifyListeners();
    save();
  }
}

class ChatItem {
  const ChatItem(this.text,
      {required this.mine, required this.time, this.isReport = false});
  final String text;
  final bool mine;
  final String time;
  final bool isReport;
  Map<String, dynamic> toJson() =>
      {'text': text, 'mine': mine, 'time': time, 'isReport': isReport};
  factory ChatItem.fromJson(Map<String, dynamic> j) => ChatItem(
        j['text'] as String? ?? '',
        mine: j['mine'] == true,
        time: j['time'] as String? ?? '',
        isReport: j['isReport'] == true,
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    Store.I.load();
    // 截图/预览用: ?tab=1..3 ?page=bind|auth|tools|watch|location|stats|lock
    final q = Uri.base.queryParameters;
    tab = int.tryParse(q['tab'] ?? '') ?? 0;
    final page = q['page'];
    if (page != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final pages = <String, Widget>{
          'bind': const BindPage(),
          'auth': const AuthPage(),
          'tools': const ToolsPage(),
          'location': const LocationPage(),
          'stats': const StatsPage(),
          'lock': const LockPage(),
          'food': const FoodPage(),
          'daily': const DailyPage(),
          'anniv': const AnniversaryPage(),
          'track': const TrackPage(),
          'watch': WatchPage(
              me: Store.I.displayMe, ta: Store.I.displayTa,
              defaultRoom: Store.I.bound ? Store.I.coupleCode : ''),
        };
        final w = pages[page];
        if (w != null && mounted) push(context, w);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = Uri.base.queryParameters;
    final preview = q.containsKey('tab') || q.containsKey('page');
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        if (!preview && Store.I.loaded && Store.I.me.isEmpty) {
          return const OnboardingPage();
        }
        return _shellBody(context);
      },
    );
  }

  Widget _shellBody(BuildContext context) {
    final pages = [
      const HomePage(),
      const ReportPage(),
      const DiscoverPage(),
      const MinePage(),
    ];
    return Scaffold(
      backgroundColor: cream,
      body: CuteBackground(
        child: SafeArea(
        bottom: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0.04, 0),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: KeyedSubtree(key: ValueKey(tab), child: pages[tab]),
        ),
        ),
      ),
      bottomNavigationBar: _CapsuleNav(
        index: tab,
        onTap: (i) => setState(() => tab = i),
      ),
    );
  }
}

class _CapsuleNav extends StatelessWidget {
  const _CapsuleNav({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    const items = [
      ('home', '首页'),
      ('chat', '消息'),
      ('compass', '发现'),
      ('person', '我的'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFD6648C).withValues(alpha: 0.28),
              blurRadius: 34,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: GestureDetector(
                  onTap: () => onTap(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: index == i ? pinkSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedScale(
                          scale: index == i ? 1.18 : 1,
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutBack,
                          child: Opacity(
                            opacity: index == i ? 1 : 0.55,
                            child: StickerIcon(items[i].$1, size: 30, bare: true),
                          ),
                        ),
                        Text(
                          items[i].$2,
                          style: TextStyle(
                            fontSize: 11,
                            color: index == i ? const Color(0xFFF06A93) : subInk,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------- 通用小件 ----------

Widget pageTitle(String title, [String? sub]) => Align(
  alignment: Alignment.centerLeft,
  child: Padding(
  padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w900,
              color: ink,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(width: 8),
          const StickerIcon('heart', size: 30, bare: true),
        ],
      ),
      if (sub != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(sub, style: const TextStyle(color: subInk, fontSize: 13)),
        ),
    ],
  ),
  ),
);

Widget clayCard({required Widget child, Color? color, VoidCallback? onTap, EdgeInsetsGeometry? padding}) =>
    CuteCard(color: color, onTap: onTap, padding: padding, child: child);

/// 图标统一走手绘贴纸 (bg/fg 仅保留兼容, 贴纸自带配色)
Widget iconTile(IconData icon, Color bg, Color fg, [double size = 44]) =>
    StickerIcon(stickerKindFor(icon), size: size + 14);

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      duration: const Duration(seconds: 2),
    ),
  );
}

void push(BuildContext context, Widget page) {
  Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}

class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: cream,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: ink,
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
        title: Row(
          children: [
            Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.w900, fontSize: 21, color: ink)),
            const SizedBox(width: 7),
            const StickerIcon('heart', size: 26, bare: true),
          ],
        ),
      ),
      extendBodyBehindAppBar: false,
      body: CuteBackground(child: SafeArea(child: child)),
    );
  }
}

class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, this.style, this.suffix = ''});
  final int value;
  final TextStyle? style;
  final String suffix;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<int>(
    tween: IntTween(begin: 0, end: value),
    duration: const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => Text('$v$suffix', style: style),
  );
}

// ---------- 新用户引导: 填自己的名字 ----------

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _nameCtrl = TextEditingController();
  DateTime? _startDay;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _startDay ?? now,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (d != null) setState(() => _startDay = d);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: cream,
      body: CuteBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: 40),
              const Center(child: StickerIcon('hearts', size: 110)),
              const SizedBox(height: 18),
              const Text('欢迎来到情侣空间',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 27, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 8),
              const Text('先填你的名字，再用随机配对码绑定另一半。\n绑定前不会有任何对方的数据。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subInk, height: 1.6)),
              const SizedBox(height: 28),
              clayCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('你的名字',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _nameCtrl,
                      maxLength: 12,
                      decoration: cuteInput('比如你的昵称'),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _startDay == null
                                ? '在一起的日子（可选）'
                                : '在一起：${_startDay!.year}-${_startDay!.month}-${_startDay!.day}',
                            style: const TextStyle(color: subInk),
                          ),
                        ),
                        CuteButton(
                          secondary: true,
                          onPressed: _pickDay,
                          child: const Text('选择日期'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: CuteButton(
                        onPressed: () {
                          final name = _nameCtrl.text.trim();
                          if (name.isEmpty) {
                            toast(context, '先填你的名字');
                            return;
                          }
                          Store.I.update(() {
                            Store.I.me = name;
                            Store.I.startDay = _startDay;
                          });
                        },
                        icon: 'heart',
                        child: const Text('进入我们的空间'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- 首页 ----------

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            pageTitle(
                '我们的空间',
                s.distanceKm != null
                    ? '相距 ${s.distanceKm!.toStringAsFixed(0)} km'
                    : (s.bound ? '已绑定 · 等待双方定位同步' : '还没绑定另一半，去双人绑定')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  // 纪念日 + 对方状态
                  clayCard(
                    color: pinkSoft,
                    onTap: () => push(context, const AnniversaryPage()),
                    child: Row(
                      children: [
                        const StickerIcon('heart', size: 62),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.bound
                                    ? '${s.displayMe} 和 ${s.displayTa} 在一起'
                                    : '还没绑定另一半',
                                style: const TextStyle(color: subInk),
                              ),
                              if (s.hasStartDay)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    CountUp(
                                      s.days,
                                      style: const TextStyle(
                                        fontSize: 40,
                                        fontWeight: FontWeight.w900,
                                        color: ink,
                                        height: 1.1,
                                      ),
                                    ),
                                    const Padding(
                                      padding:
                                          EdgeInsets.only(bottom: 6, left: 4),
                                      child: Text('天'),
                                    ),
                                    const SizedBox(width: 10),
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: CuteTag(
                                        Text(
                                            '距 ${s.days + s.to100} 天还有 ${s.to100} 天'),
                                      ),
                                    ),
                                  ],
                                )
                              else
                                const Padding(
                                  padding: EdgeInsets.only(top: 6),
                                  child: Text('点这里设置在一起的日子',
                                      style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          color: ink)),
                                ),
                            ],
                          ),
                        ),
                        const StickerIcon('chevron', size: 26, bare: true),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // 对方状态卡
                  clayCard(
                    onTap: () => push(context, const LocationPage()),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CuteAvatar(name: s.ta.isEmpty ? '?' : s.ta),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.displayTa,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: ink,
                                    ),
                                  ),
                                  Text(
                                    s.partnerOnline
                                        ? '刚刚打开了情侣空间'
                                        : (s.bound ? '对方暂时不在线' : '绑定后这里显示对方状态'),
                                    style: const TextStyle(color: subInk, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            CuteTag(Text(s.partnerOnline ? '在线' : '离线')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            const _Stat(Icons.directions_walk, '--', '今日步数'),
                            _Stat(Icons.battery_charging_full,
                                s.partnerBattery != null ? '${s.partnerBattery}%' : '--',
                                s.partnerCharging ? '充电中' : '对方电量'),
                            // 通用 WiFi: 标题 WiFi, 下面是对方正在连接的 WiFi 名
                            _Stat(Icons.wifi, 'WiFi', s.partnerWifiLabel),
                            const _Stat(Icons.wb_sunny_outlined, '--', '对方天气'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // 功能入口
                  GridView.count(
                    crossAxisCount: 4,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.78,
                    children: [
                      _Entry(Icons.location_on_outlined, '实时定位', pinkSoft, pink,
                          () => push(context, const LocationPage())),
                      _Entry(Icons.route_outlined, '定位轨迹', blueSoft, blue,
                          () => push(context, const TrackPage())),
                      _Entry(Icons.restaurant_outlined, '今天吃什么', yellowSoft, yellow,
                          () => push(context, const FoodPage())),
                      _Entry(Icons.favorite_border, '心动日常', pinkSoft, pink,
                          () => push(context, const DailyPage())),
                      _Entry(Icons.phone_android_outlined, 'Ta 的手机', purpleSoft, purple,
                          () => push(context, const StatsPage())),
                      _Entry(Icons.lock_outline, '锁屏状态', blueSoft, blue,
                          () => push(context, const LockPage())),
                      _Entry(Icons.build_outlined, '情侣工具', greenSoft, green,
                          () => push(context, const ToolsPage())),
                      _Entry(Icons.link, '双人绑定', yellowSoft, yellow,
                          () => push(context, const BindPage())),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // 今日停留: 没有真实同步数据时只显示空状态
                  clayCard(
                    onTap: () => push(context, const TrackPage()),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '今日停留',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                  fontSize: 16,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                '暂无停留记录。绑定另一半并开启定位后，这里会显示对方今天停留过的地方。',
                                style: TextStyle(color: subInk, height: 1.5),
                              ),
                            ],
                          ),
                        ),
                        CuteRing(value: 0, size: 104, color: green,
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '--',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                              Text(
                                '今日步数',
                                style: TextStyle(fontSize: 10, color: subInk),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.value, this.label);
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      StickerIcon(stickerKindFor(icon), size: 38, bare: true),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700, color: ink)),
      Text(label, style: const TextStyle(fontSize: 11, color: subInk)),
    ],
  );
}

class _Entry extends StatelessWidget {
  const _Entry(this.icon, this.label, this.bg, this.fg, this.onTap);
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => clayCard(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        iconTile(icon, bg, fg, 50),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: const TextStyle(fontSize: 12, color: ink, fontWeight: FontWeight.w900),
        ),
      ],
    ),
  );
}

// ---------- 自动报备 / 消息 ----------
// 真同步: 消息和对方报备经情侣码频道收发 (Store.timeline), 无演示气泡、无自动回复

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    Store.I.sendChat(t);
    _ctrl.clear();
  }

  Widget _empty(Store s) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: clayCard(
          color: pinkSoft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const StickerIcon('hearts', size: 84),
              const SizedBox(height: 12),
              Text(
                s.bound ? '还没有消息' : '还没绑定另一半',
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w900, color: ink),
              ),
              const SizedBox(height: 8),
              Text(
                s.bound
                    ? '对方的自动报备和聊天会出现在这里。\n发一句试试，只有对方能收到。'
                    : '绑定后这里才是你们的聊天和自动报备。\n未绑定时不会有任何对方的消息。',
                textAlign: TextAlign.center,
                style: const TextStyle(color: subInk, height: 1.6),
              ),
              if (!s.bound) ...[
                const SizedBox(height: 16),
                CuteButton(
                  onPressed: () => push(context, const BindPage()),
                  icon: 'hearts',
                  child: const Text('去双人绑定'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _bubble(ChatItem b) {
    return Align(
      alignment: b.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          gradient: b.mine
              ? const LinearGradient(colors: [Color(0xFFFF9EB8), cutePink])
              : null,
          color: b.mine
              ? null
              : (b.isReport ? const Color(0xFFFFF7E3) : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(26),
            topRight: const Radius.circular(26),
            bottomLeft: Radius.circular(b.mine ? 26 : 8),
            bottomRight: Radius.circular(b.mine ? 8 : 26),
          ),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: ink.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (b.isReport) ...[
              const StickerIcon('chat', size: 30, bare: true),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                b.text,
                style: TextStyle(
                  color: b.mine ? Colors.white : ink,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              b.time,
              style: TextStyle(
                fontSize: 10,
                color: b.mine ? Colors.white70 : subInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        final items = s.timeline;
        return Column(
          children: [
            pageTitle(
                '消息',
                s.bound
                    ? (s.partnerOnline
                        ? '${s.displayTa} 在线 · 自动报备和聊天在这里'
                        : '已绑定 ${s.displayTa} · 等对方打开 App')
                    : '绑定另一半后，聊天和自动报备在这里'),
            Expanded(
              child: items.isEmpty
                  ? _empty(s)
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      itemCount: items.length,
                      itemBuilder: (context, i) =>
                          _bubble(items[items.length - 1 - i]),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      enabled: s.bound,
                      decoration:
                          cuteInput(s.bound ? '和 Ta 说点什么…' : '绑定后才能聊天'),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CuteButton(
                    onPressed: s.bound ? _send : null,
                    icon: 'send',
                    child: const Text('发送'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------- 发现 ----------

class DiscoverPage extends StatelessWidget {
  const DiscoverPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        pageTitle('发现', '一起吃、一起记、一起玩'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              _bigEntry(
                context,
                Icons.restaurant_outlined,
                '今天吃什么',
                '随机抽菜 · 投票定菜单',
                yellowSoft,
                yellow,
                () => push(context, const FoodPage()),
              ),
              _bigEntry(
                context,
                Icons.favorite_border,
                '心动日常',
                '今日打卡 · 恋爱清单 · 双人留言',
                pinkSoft,
                pink,
                () => push(context, const DailyPage()),
              ),
              _bigEntry(
                context,
                Icons.movie_outlined,
                '一起看片',
                '绑定后自动配对 · 搜片同步播放',
                pinkSoft,
                pink,
                () => push(
                  context,
                  WatchPage(
                    me: Store.I.displayMe,
                    ta: Store.I.displayTa,
                    defaultRoom: Store.I.bound ? Store.I.coupleCode : '',
                  ),
                ),
              ),
              _bigEntry(
                context,
                Icons.celebration_outlined,
                '情侣纪念日',
                '在一起天数 · 重要日子倒数',
                purpleSoft,
                purple,
                () => push(context, const AnniversaryPage()),
              ),
              _bigEntry(
                context,
                Icons.build_outlined,
                '情侣工具',
                '锁机 · 截屏 · 语音 · 一起看片',
                greenSoft,
                green,
                () => push(context, const ToolsPage()),
              ),
              _bigEntry(
                context,
                Icons.route_outlined,
                '定位轨迹',
                '停留地点 · 轨迹回放 · 到达提醒',
                blueSoft,
                blue,
                () => push(context, const TrackPage()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bigEntry(
    BuildContext context,
    IconData icon,
    String title,
    String sub,
    Color bg,
    Color fg,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: clayCard(
      color: bg,
      onTap: onTap,
      child: Row(
        children: [
          iconTile(icon, Colors.white, fg, 58),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                Text(sub, style: const TextStyle(color: subInk, fontSize: 12)),
              ],
            ),
          ),
          const StickerIcon('chevron', size: 26, bare: true),
        ],
      ),
    ),
  );
}

// ---------- 今天吃什么 ----------

class FoodPage extends StatefulWidget {
  const FoodPage({super.key});
  @override
  State<FoodPage> createState() => _FoodPageState();
}

class _FoodPageState extends State<FoodPage> {
  static const dishes = [
    '麻辣烫', '黄焖鸡米饭', '牛肉面', '饺子', '烤肉拌饭', '酸辣粉',
    '番茄鸡蛋面', '锅包肉', '地三鲜盖饭', '馄饨', '炸酱面', '火锅',
  ];
  String current = '点下面抽一道';
  bool rolling = false;
  Timer? _timer;

  void _roll() {
    if (rolling) return;
    setState(() => rolling = true);
    var n = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 80), (t) {
      setState(() => current = dishes[Random().nextInt(dishes.length)]);
      if (++n > 16) {
        t.cancel();
        setState(() => rolling = false);
        Store.I.update(() => Store.I.todayDish = current);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '今天吃什么',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            clayCard(
              color: yellowSoft,
              child: Column(
                children: [
                  const Text('纠结的时候交给命运', style: TextStyle(color: subInk)),
                  const SizedBox(height: 12),
                  AnimatedScale(
                    scale: rolling ? 1.12 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: Text(
                      current,
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  CuteButton(
                    onPressed: _roll,
                    icon: 'dice',
                    child: Text(rolling ? '抽取中…' : '随机抽一道'),
                  ),
                  if (Store.I.todayDish != null) ...[
                    const SizedBox(height: 10),
                    CuteTag(Text('今日菜单：${Store.I.todayDish}')),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '菜单投票',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
            ),
            const SizedBox(height: 10),
            for (final d in dishes.take(6)) _voteRow(d),
            const SizedBox(height: 16),
            clayCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '我做的菜 / 外卖清单',
                    style: TextStyle(fontWeight: FontWeight.w700, color: ink),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '把拿手菜和常点外卖记在这里，下次直接照单点。',
                    style: TextStyle(color: subInk, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  CuteButton(secondary: true, 
                    onPressed: () => toast(context, '已加入清单（本地保存）'),
                    icon: 'add',
                    child: const Text('添加一道'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _voteRow(String dish) {
    final v = Store.I.votes[dish] ?? 0;
    final total = Store.I.votes.values.fold(0, (a, b) => a + b);
    final pct = total == 0 ? 0.0 : v / total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: clayCard(
        onTap: () => Store.I.update(
          () => Store.I.votes[dish] = (Store.I.votes[dish] ?? 0) + 1,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(dish, style: const TextStyle(fontWeight: FontWeight.w700, color: ink)),
                  const SizedBox(height: 6),
                  CuteProgressBar(value: pct, color: yellow),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Text(
              '$v 票 · ${(pct * 100).round()}%',
              style: const TextStyle(color: subInk, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- 心动日常 ----------

class DailyPage extends StatefulWidget {
  const DailyPage({super.key});
  @override
  State<DailyPage> createState() => _DailyPageState();
}

class _DailyPageState extends State<DailyPage> {
  static const tasks = [
    '一起吃一顿火锅', '去看一次日落', '互写一封信', '一起拍一组照片',
    '为对方做一顿饭', '一起去旅行', '看同一场电影', '养一盆植物',
  ];
  final List<String> _notes = [];
  final _ctrl = TextEditingController();
  int _hearts = 0;

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '心动日常',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final done = Store.I.checked.length;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: pinkSoft,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            Store.I.hasStartDay
                                ? '在一起 ${Store.I.days} 天'
                                : '心动日常',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: ink,
                            ),
                          ),
                          Text(
                            '恋爱清单完成 $done/${tasks.length}',
                            style: const TextStyle(color: subInk),
                          ),
                          const SizedBox(height: 10),
                          CuteProgressBar(
                            value: tasks.isEmpty ? 0 : done / tasks.length,
                            color: pink,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    GestureDetector(
                      onTap: () => setState(() => _hearts++),
                      child: AnimatedScale(
                        scale: 1 + (_hearts % 2) * 0.15,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutBack,
                        child: Column(
                          children: [
                            const StickerIcon('heart', size: 64),
                            Text('$_hearts', style: const TextStyle(color: subInk)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '恋爱清单',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
              ),
              const SizedBox(height: 10),
              CuteGroup(
                children: [
                  for (final t in tasks)
                    CuteListTile(
                      title: Text(t),
                      subtitle: Text(Store.I.checked.contains(t) ? '已完成' : '待完成'),
                      trailing: CuteSwitch(
                        value: Store.I.checked.contains(t),
                        onChanged: (on) => Store.I.update(() {
                          on
                              ? Store.I.checked.add(t)
                              : Store.I.checked.remove(t);
                        }),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                '留言',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
              ),
              const SizedBox(height: 10),
              if (_notes.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text('还没有留言，写一句想对 Ta 说的话吧。',
                      style: TextStyle(color: subInk)),
                ),
              for (final n in _notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: clayCard(child: Text(n, style: const TextStyle(color: ink))),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      decoration: cuteInput('写一句想对 Ta 说的话'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CuteButton(
                    onPressed: () {
                      if (_ctrl.text.trim().isEmpty) return;
                      setState(() => _notes.insert(0, _ctrl.text.trim()));
                      _ctrl.clear();
                    },
                    child: const Text('留言'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------- 纪念日 ----------

class AnniversaryPage extends StatelessWidget {
  const AnniversaryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '情侣纪念日',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: pinkSoft,
                child: Column(
                  children: [
                    const StickerIcon('heart', size: 104),
                    const SizedBox(height: 8),
                    Text(
                      s.bound
                          ? '${s.displayMe} 和 ${s.displayTa}'
                          : '还没绑定另一半',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: ink),
                    ),
                    if (s.hasStartDay) ...[
                      CountUp(
                        s.days,
                        suffix: ' 天',
                        style: const TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w900,
                          color: ink,
                        ),
                      ),
                      Text(
                        '在一起的日子：${s.startDay!.year}-${s.startDay!.month}-${s.startDay!.day}',
                        style: const TextStyle(color: subInk),
                      ),
                    ] else ...[
                      const SizedBox(height: 10),
                      const Text('还没设置在一起的日子',
                          style: TextStyle(color: subInk)),
                    ],
                    const SizedBox(height: 14),
                    CuteButton(
                      secondary: true,
                      onPressed: () async {
                        final now = DateTime.now();
                        final d = await showDatePicker(
                          context: context,
                          initialDate: s.startDay ?? now,
                          firstDate: DateTime(2000),
                          lastDate: now,
                        );
                        if (d != null) s.update(() => s.startDay = d);
                      },
                      child: Text(s.hasStartDay ? '修改日期' : '设置在一起的日子'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (s.hasStartDay)
                CuteGroup(
                  children: [
                    CuteListTile(
                      title: Text('${s.days + s.to100} 天纪念日'),
                      subtitle: Text('还有 ${s.to100} 天'),
                      trailing: const CuteTag(Text('倒数中')),
                    ),
                    CuteListTile(
                      title: const Text('下一个周年'),
                      subtitle: Text('还有 ${s.toAnniversary ?? 0} 天'),
                    ),
                  ],
                ),
              const SizedBox(height: 14),
              CuteGroup(
                children: [
                  for (final k in ['纪念日每天提醒', '开屏显示天数'])
                    CuteListTile(
                      title: Text(k),
                      trailing: CuteSwitch(
                        value: s.toggles[k] ?? false,
                        onChanged: (v) => s.update(() => s.toggles[k] = v),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------- 实时定位 / 轨迹 ----------

class _MapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xFFEAF3E4);
    canvas.drawRect(Offset.zero & size, bg);
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, size.height * 0.7), Offset(size.width, size.height * 0.35), road);
    canvas.drawLine(Offset(size.width * 0.25, 0), Offset(size.width * 0.55, size.height), road);
    canvas.drawLine(Offset(0, size.height * 0.25), Offset(size.width * 0.8, size.height * 0.9), road);
    final river = Paint()
      ..color = const Color(0xFFBFE0F5)
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(-10, size.height * 0.15)
      ..quadraticBezierTo(size.width * 0.4, size.height * 0.45, size.width + 10, size.height * 0.2);
    canvas.drawPath(path, river);
    final park = Paint()..color = const Color(0xFFCDE8C0);
    canvas.drawCircle(Offset(size.width * 0.78, size.height * 0.72), 52, park);
    canvas.drawCircle(Offset(size.width * 0.15, size.height * 0.85), 40, park);
    // 两人连线
    final link = Paint()
      ..color = pink
      ..strokeWidth = 3;
    const dash = 8.0;
    final a = Offset(size.width * 0.3, size.height * 0.62);
    final b = Offset(size.width * 0.72, size.height * 0.3);
    final total = (b - a).distance;
    for (var d = 0.0; d < total; d += dash * 2) {
      final p1 = Offset.lerp(a, b, d / total)!;
      final p2 = Offset.lerp(a, b, min(d + dash, total) / total)!;
      canvas.drawLine(p1, p2, link);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Widget _pin(String name, Color color) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: ink.withValues(alpha: 0.12), blurRadius: 8)],
      ),
      child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, color: ink, fontSize: 12)),
    ),
    const StickerIcon('pin', size: 48, bare: true),
  ],
);

class LocationPage extends StatelessWidget {
  const LocationPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '实时定位',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: SizedBox(
              height: 380,
              child: Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: _MapPainter())),
                  if (Store.I.myLat != null)
                    Positioned(left: 70, top: 190, child: _pin(Store.I.displayMe, blue)),
                  if (Store.I.partnerLat != null)
                    Positioned(right: 60, top: 70, child: _pin(Store.I.displayTa, pink)),
                  if (Store.I.myLat == null && Store.I.partnerLat == null)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          '暂无位置\n绑定另一半并开启定位后，这里显示你们的位置',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w800,
                              height: 1.6),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 14,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          Store.I.distanceKm != null
                              ? '相距 ${Store.I.distanceKm!.toStringAsFixed(0)} km'
                              : (Store.I.bound ? '等待定位同步' : '还没绑定另一半'),
                          style: const TextStyle(fontWeight: FontWeight.w700, color: ink),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          clayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Store.I.bound
                      ? '${Store.I.displayTa} · ${Store.I.partnerOnline ? '在线' : '暂时不在线'}'
                      : '另一半 · 未绑定',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
                ),
                const SizedBox(height: 6),
                Text(
                  '电量 ${Store.I.partnerBattery ?? '--'}%${Store.I.partnerCharging ? ' 充电中' : ''} · WiFi：${Store.I.partnerWifiLabel}',
                  style: const TextStyle(color: subInk),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: CuteButton(
                        onPressed: () async {
                          final st = Store.I;
                          if (st.partnerLat == null) {
                            toast(context, '还没收到对方位置：双方绑定并在授权中心开定位后自动同步');
                            return;
                          }
                          final uri = Uri.parse(
                              'geo:${st.partnerLat},${st.partnerLng}?q=${st.partnerLat},${st.partnerLng}(${st.displayTa})');
                          if (!await launchUrl(uri)) {
                            toast(context, '打不开地图应用');
                          }
                        },
                        icon: 'pin',
                        child: const Text('去找 Ta'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CuteButton(secondary: true, 
                        onPressed: () => push(context, const TrackPage()),
                        icon: 'route',
                        child: const Text('看轨迹'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '说明：绑定后双方在授权中心开启定位，位置经情侣码频道实时同步；地图底图为示意。',
            style: TextStyle(color: subInk, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class TrackPage extends StatelessWidget {
  const TrackPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '定位轨迹',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: blueSoft,
                child: Column(
                  children: [
                    const StickerIcon('route', size: 84),
                    const SizedBox(height: 12),
                    Text(
                      s.bound ? '暂无轨迹记录' : '还没绑定另一半',
                      style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: ink),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '绑定并开启定位后，对方的停留地点和轨迹会同步到这里。\n现在没有任何记录，不会显示假轨迹。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: subInk, height: 1.6),
                    ),
                    const SizedBox(height: 16),
                    CuteButton(
                      onPressed: () => push(
                          context,
                          s.bound
                              ? const AuthPage()
                              : const BindPage()),
                      icon: s.bound ? 'lock' : 'hearts',
                      child: Text(s.bound ? '去授权中心开定位' : '去双人绑定'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              clayCard(
                child: Row(
                  children: [
                    const CuteRing(value: 0, size: 96, color: green,
                      child: Text(
                        '--\n步',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w800, color: ink),
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('今日运动', style: TextStyle(fontWeight: FontWeight.w800, color: ink, fontSize: 16)),
                          SizedBox(height: 4),
                          Text('暂无运动数据', style: TextStyle(color: subInk)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------- Ta 的手机 ----------

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'Ta 的手机',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(child: _bigStat('--', '屏幕时间')),
                  const SizedBox(width: 12),
                  Expanded(child: _bigStat('--', '解锁次数')),
                  const SizedBox(width: 12),
                  Expanded(child: _bigStat('--', '昨夜睡眠')),
                ],
              ),
              const SizedBox(height: 14),
              clayCard(
                color: purpleSoft,
                child: Column(
                  children: [
                    const StickerIcon('phone', size: 84),
                    const SizedBox(height: 12),
                    Text(
                      s.bound ? '暂无 App 使用数据' : '还没绑定另一半',
                      style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: ink),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '对方在自己手机的授权中心开启「使用情况访问」并同步后，\n这里才会显示真实的 App 使用统计。现在不显示示例数据。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: subInk, height: 1.6),
                    ),
                    const SizedBox(height: 16),
                    CuteButton(
                      secondary: true,
                      onPressed: () => push(context,
                          s.bound ? const AuthPage() : const BindPage()),
                      icon: s.bound ? 'lock' : 'hearts',
                      child: Text(s.bound ? '去授权中心开启' : '去双人绑定'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              clayCard(
                child: Row(
                  children: [
                    const StickerIcon('battery', size: 54),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.partnerBattery != null
                                ? '对方电量 ${s.partnerBattery}%${s.partnerCharging ? ' · 充电中' : ''}'
                                : '对方电量 --',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, color: ink),
                          ),
                          const SizedBox(height: 4),
                          Text('WiFi：${s.partnerWifiLabel}',
                              style: const TextStyle(
                                  color: subInk, fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _bigStat(String v, String label) => clayCard(
    child: Column(
      children: [
        Text(v, style: const TextStyle(fontWeight: FontWeight.w900, color: ink, fontSize: 16)),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: subInk, fontSize: 11)),
      ],
    ),
  );
}

// ---------- 情侣工具 ----------

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});
  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  bool sharing = false;
  int shareSecs = 0;
  Timer? _timer;

  void _toggleShare() {
    setState(() {
      sharing = !sharing;
      if (!sharing) shareSecs = 0;
    });
    _timer?.cancel();
    if (sharing) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => shareSecs++);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _confirm(
    String title,
    String body,
    String ok,
    VoidCallback done,
  ) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9FB),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
            side: const BorderSide(color: Colors.white, width: 2)),
        title: Row(children: [
          const StickerIcon('wand', size: 46),
          const SizedBox(width: 10),
          Expanded(child: Text(title,
              style: const TextStyle(fontWeight: FontWeight.w900, color: ink))),
        ]),
        content: Text(body, style: const TextStyle(color: subInk, height: 1.5)),
        actions: [
          CuteButton(
            secondary: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          CuteButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ok),
          ),
        ],
      ),
    );
    if (r == true && mounted) done();
  }

  void _sendTool(String tool, String label) {
    if (!Store.I.bound) {
      toast(context, '先绑定另一半，绑定后请求自动发到对方手机');
      push(context, const BindPage());
      return;
    }
    SyncService.I.publishToolRequest(tool);
    toast(context, '$label 请求已发送，等对方同意');
  }

  @override
  Widget build(BuildContext context) {
    final mm = (shareSecs ~/ 60).toString().padLeft(2, '0');
    final ss = (shareSecs % 60).toString().padLeft(2, '0');
    return SubPage(
      title: '情侣工具',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _tool(
            Icons.lock_outline,
            '一键锁机',
            '让 Ta 放下手机休息一会儿',
            yellowSoft,
            yellow,
            () => _confirm(
              '一键锁机',
              '请求会实时发到对方手机，对方同意且已开启设备管理员授权后锁定。',
              '发送请求',
              () => _sendTool('lock', '锁机'),
            ),
          ),
          _tool(
            Icons.screenshot_monitor_outlined,
            '实时截屏',
            '看 Ta 现在的屏幕（需对方授权）',
            purpleSoft,
            purple,
            () => _confirm(
              '实时截屏',
              '请求会实时发到对方手机，对方同意后还需在系统录屏弹窗里确认。',
              '发送请求',
              () => _sendTool('screenshot', '截屏'),
            ),
          ),
          _tool(
            Icons.mic_none_outlined,
            '实时语音',
            '不用打字，按住就聊',
            greenSoft,
            green,
            () async {
              final st = await Permission.microphone.request();
              if (!context.mounted) return;
              if (!st.isGranted) {
                toast(context, '先允许麦克风权限才能语音');
                return;
              }
              _sendTool('voice', '语音');
            },
          ),
          _tool(
            Icons.movie_outlined,
            '一起看片',
            '绑定后自动配对 · 搜片同步播放',
            pinkSoft,
            pink,
            () => push(
              context,
              WatchPage(
                me: Store.I.displayMe,
                ta: Store.I.displayTa,
                defaultRoom: Store.I.bound ? Store.I.coupleCode : '',
              ),
            ),
          ),
          const SizedBox(height: 6),
          clayCard(
            child: Row(
              children: [
                const StickerIcon('camera', size: 72),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '屏幕共享',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink),
                      ),
                      Text(
                        sharing ? '共享中 $mm:$ss' : '把你的屏幕分享给 Ta',
                        style: const TextStyle(color: subInk, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                CuteSwitch(value: sharing, onChanged: (_) => _toggleShare()),
              ],
            ),
          ),
          const SizedBox(height: 12),
          clayCard(
            color: pinkSoft,
            onTap: () => _confirm(
              '紧急联系',
              Store.I.partnerPhone.isEmpty
                  ? '还没填对方手机号，先去双人绑定页填，之后这里一键拨打。'
                  : '将拨打对方电话 ${Store.I.partnerPhone}。',
              Store.I.partnerPhone.isEmpty ? '去填写' : '拨打',
              () async {
                if (Store.I.partnerPhone.isEmpty) {
                  push(context, const BindPage());
                } else {
                  await launchUrl(Uri.parse('tel:${Store.I.partnerPhone}'));
                }
              },
            ),
            child: const Row(
              children: [
                StickerIcon('sos', size: 72),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '紧急联系',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink),
                      ),
                      Text('静音也能响 · 一键找到 Ta', style: TextStyle(color: subInk, fontSize: 12)),
                    ],
                  ),
                ),
                StickerIcon('chevron', size: 26, bare: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tool(
    IconData icon,
    String title,
    String sub,
    Color bg,
    Color fg,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: clayCard(
      color: bg,
      onTap: onTap,
      child: Row(
        children: [
          StickerIcon(
              title == '一键锁机' ? 'lockYellow' : stickerKindFor(icon),
              size: 72),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink),
                ),
                Text(sub, style: const TextStyle(color: subInk, fontSize: 12)),
              ],
            ),
          ),
          const StickerIcon('chevron', size: 26, bare: true),
        ],
      ),
    ),
  );
}

// ---------- 锁屏状态 ----------

class LockPage extends StatelessWidget {
  const LockPage({super.key});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return SubPage(
      title: '锁屏状态',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2B2440), Color(0xFF574B7A)],
            ),
            borderRadius: BorderRadius.circular(40),
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 30),
              Text(
                '$hh:$mm',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 64,
                  fontWeight: FontWeight.w200,
                ),
              ),
              Text(
                Store.I.hasStartDay
                    ? '${now.month}月${now.day}日 · 在一起 ${Store.I.days} 天'
                    : '${now.month}月${now.day}日',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 36),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CuteAvatar(name: Store.I.ta.isEmpty ? '?' : Store.I.ta),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            Store.I.bound
                                ? '${Store.I.displayTa}${Store.I.distanceKm != null ? ' · 相距 ${Store.I.distanceKm!.toStringAsFixed(0)} km' : ' · 等待定位同步'}'
                                : '另一半 · 未绑定',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const StickerIcon('heart', size: 30, bare: true),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        const _LockStat(Icons.directions_walk, '-- 步'),
                        _LockStat(Icons.battery_charging_full, '${Store.I.partnerBattery ?? '--'}%'),
                        _LockStat(Icons.wifi, Store.I.partnerWifiLabel),
                      ],
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const Text(
                '锁屏小组件预览 · 真机需添加桌面/锁屏小组件',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class _LockStat extends StatelessWidget {
  const _LockStat(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      StickerIcon(stickerKindFor(icon), size: 36, bare: true),
      const SizedBox(height: 4),
      Text(text, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ],
  );
}

// ---------- 双人绑定 ----------

class BindPage extends StatefulWidget {
  const BindPage({super.key});
  @override
  State<BindPage> createState() => _BindPageState();
}

class _BindPageState extends State<BindPage> {
  final _codeCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _meCtrl = TextEditingController();
  final _taCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _phoneCtrl.text = Store.I.partnerPhone;
    _meCtrl.text = Store.I.me;
    _taCtrl.text = Store.I.ta;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _phoneCtrl.dispose();
    _meCtrl.dispose();
    _taCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '双人绑定',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!s.bound) ...[
                clayCard(
                  color: yellowSoft,
                  child: Column(
                    children: [
                      const Text('我的配对码（随机生成）',
                          style: TextStyle(color: subInk)),
                      const SizedBox(height: 8),
                      Text(
                        s.myCode,
                        style: const TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 6,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text('把这个 6 位码发给另一半，对方输入即可绑定',
                          style: TextStyle(color: subInk)),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CuteButton(
                            secondary: true,
                            onPressed: s.regenerateMyCode,
                            icon: 'dice',
                            child: const Text('换一个'),
                          ),
                          const SizedBox(width: 10),
                          CuteButton(
                            onPressed: () {
                              s.bindWithMyCode();
                              toast(context, '已用你的配对码等待对方输入绑定');
                            },
                            icon: 'hearts',
                            child: const Text('发给 Ta 并等待'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                clayCard(
                  color: pinkSoft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('输入 Ta 的配对码',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: ink)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _codeCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              decoration: cuteInput('6 位数字配对码'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CuteButton(
                            onPressed: () {
                              if (s.bindWithCode(_codeCtrl.text)) {
                                toast(context, '绑定成功，一起看片会自动配对');
                              } else {
                                toast(context, '配对码是 6 位数字，检查一下');
                              }
                            },
                            icon: 'hearts',
                            child: const Text('绑定'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ] else ...[
                clayCard(
                  color: pinkSoft,
                  child: Column(
                    children: [
                      const StickerIcon('hearts', size: 72),
                      const SizedBox(height: 8),
                      Text('已与 ${s.displayTa} 绑定',
                          style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      const SizedBox(height: 4),
                      Text('情侣码 ${s.coupleCode} · ${s.partnerOnline ? '对方在线' : '等对方打开 App'}',
                          style: const TextStyle(color: subInk)),
                      const SizedBox(height: 4),
                      Text('对方 WiFi：${s.partnerWifiLabel}',
                          style: const TextStyle(color: subInk)),
                      const SizedBox(height: 6),
                      const Text('一起看片、报备、定位都会用这个码自动配对，不用再输房间码',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: subInk, fontSize: 12)),
                      const SizedBox(height: 14),
                      CuteButton(
                        secondary: true,
                        onPressed: () => s.unbind(),
                        child: const Text('解除绑定'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              clayCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('我们的名字与紧急电话',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                            child: TextField(
                                controller: _meCtrl,
                                decoration: cuteInput('我的名字'))),
                        const SizedBox(width: 10),
                        Expanded(
                            child: TextField(
                                controller: _taCtrl,
                                decoration: cuteInput('Ta 的名字'))),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: cuteInput('Ta 的手机号（紧急联系一键拨打）'),
                    ),
                    const SizedBox(height: 12),
                    CuteButton(
                      onPressed: () {
                        if (_meCtrl.text.trim().isEmpty) {
                          toast(context, '先填你的名字');
                          return;
                        }
                        s.update(() {
                          s.me = _meCtrl.text.trim();
                          s.ta = _taCtrl.text.trim();
                          s.partnerPhone = _phoneCtrl.text.trim();
                        });
                        if (s.bound) {
                          SyncService.I.me = s.displayMe;
                          SyncService.I.publishStatus();
                        }
                        toast(context, '已保存');
                      },
                      icon: 'heart',
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                '权限开关（双方同意才生效）',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink),
              ),
              const SizedBox(height: 10),
              CuteGroup(
                children: [
                  for (final k in ['定位共享', '自动报备', 'App 使用记录', '屏幕共享'])
                    CuteListTile(
                      title: Text(k),
                      subtitle: Text(s.toggles[k]! ? '已开启' : '已关闭'),
                      trailing: CuteSwitch(
                        value: s.toggles[k]!,
                        onChanged: (v) => s.update(() => s.toggles[k] = v),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              CuteButton(
                onPressed: () => push(context, const AuthPage()),
                icon: 'lock',
                child: const Text('去授权中心开系统权限'),
              ),
              const SizedBox(height: 12),
              const Text(
                '公开使用说明：任何人下载后用随机配对码即可绑定自己的另一半；定位、报备、App 记录都需双方主动授权，随时可关。配对码别告诉外人。',
                style: TextStyle(color: subInk, fontSize: 12, height: 1.5),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------- 授权中心 ----------

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  String _loc = '未检查';
  String _mic = '未检查';
  String _noti = '未检查';

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final loc = await Permission.locationWhenInUse.status;
      final mic = await Permission.microphone.status;
      final noti = await Permission.notification.status;
      if (!mounted) return;
      setState(() {
        _loc = loc.isGranted ? '已开启' : '未开启';
        _mic = mic.isGranted ? '已开启' : '未开启';
        _noti = noti.isGranted ? '已开启' : '未开启';
      });
    } catch (_) {}
  }

  Future<void> _openSettings(String action, String fallback) async {
    if (kIsWeb) {
      toast(context, '网页版没有系统授权页，请在安卓 App 里开启');
      return;
    }
    try {
      await AndroidIntent(action: action).launch();
    } catch (_) {
      toast(context, fallback);
    }
  }

  Widget _row(String title, String desc, String status, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: clayCard(
          onTap: onTap,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 3),
                    Text(desc,
                        style: const TextStyle(color: subInk, fontSize: 12, height: 1.4)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              CuteTag(Text(status)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return SubPage(
      title: '授权中心',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            '这些功能要在各自手机上授权后才生效。开启后状态会经情侣码自动同步给对方。',
            style: TextStyle(color: subInk, height: 1.5),
          ),
          const SizedBox(height: 14),
          _row('定位共享', '开启后双方位置与距离实时同步，轨迹按停留记录。', _loc,
              () async {
            final st = await Permission.locationWhenInUse.request();
            await _check();
            if (st.isGranted) await s.refreshMyStatus();
          }),
          _row(
              'WiFi 名称',
              '安卓规定读 WiFi 名要定位权限。当前本机 WiFi：${s.myWifi.isEmpty ? '未读到（开定位后刷新）' : s.myWifi}；对方 WiFi：${s.partnerWifiLabel}',
              s.myWifi.isEmpty ? '待读取' : '已读取', () async {
            await Permission.locationWhenInUse.request();
            await s.refreshMyStatus();
            await _check();
            if (mounted) setState(() {});
          }),
          _row('App 使用记录', '在系统页给「情侣空间」开「使用情况访问」，对方才能看到你的 App 统计。',
              '去系统开启',
              () => _openSettings(
                  'android.settings.USAGE_ACCESS_SETTINGS', '请在系统设置里搜「使用情况访问」')),
          _row('一键锁机', '锁机需设备管理员授权。在系统安全设置里开启后，对方请求经你同意即可锁定。',
              '去系统开启',
              () => _openSettings(
                  'android.settings.SECURITY_SETTINGS', '请在系统设置里搜「设备管理员」')),
          _row('实时截屏', '每次截屏/录屏安卓都会弹系统确认框，无法绕过；对方请求会先发到你手机，你同意后再确认录屏。',
              '请求制', () => toast(context, '在情侣工具里发送截屏请求，对方同意后确认')),
          _row('实时语音', '开启麦克风后可在情侣工具里发起语音请求。', _mic, () async {
            await Permission.microphone.request();
            await _check();
          }),
          _row('通知', '报备、锁机截屏请求、紧急联系靠通知提醒。', _noti, () async {
            await Permission.notification.request();
            await _check();
          }),
        ],
      ),
    );
  }
}

// ---------- 我的 ----------

class MinePage extends StatelessWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            pageTitle('我的'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  clayCard(
                    child: Row(
                      children: [
                        CuteAvatar(name: s.me.isEmpty ? '我' : s.me, blue: true),
                        const SizedBox(width: 6),
                        const StickerIcon('heart', size: 26, bare: true),
                        const SizedBox(width: 6),
                        CuteAvatar(name: s.ta.isEmpty ? '?' : s.ta),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.bound
                                    ? '${s.displayMe} 和 ${s.displayTa}'
                                    : s.displayMe,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                              Text(
                                s.bound
                                    ? '${s.hasStartDay ? '在一起 ${s.days} 天 · ' : ''}情侣码 ${s.coupleCode}'
                                    : '未绑定 · 去双人绑定另一半',
                                style: const TextStyle(color: subInk, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  CuteGroup(
                    children: [
                      CuteListTile(
                        leading: const StickerIcon('hearts', size: 52),
                        title: const Text('双人绑定'),
                        subtitle: const Text('随机配对码、绑定状态'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const BindPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('lock', size: 52),
                        title: const Text('锁屏状态'),
                        subtitle: const Text('锁屏也能看 Ta'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const LockPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('phone', size: 52),
                        title: const Text('Ta 的手机'),
                        subtitle: const Text('屏幕时间、App 统计'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const StatsPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('wand', size: 52),
                        title: const Text('情侣工具'),
                        subtitle: const Text('锁机、截屏、语音、一起看片'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const ToolsPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('lock', size: 52),
                        title: const Text('授权中心'),
                        subtitle: const Text('定位 / WiFi / 使用记录 / 锁机 / 语音'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const AuthPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('star', size: 52),
                        title: const Text('关于与开源许可'),
                        subtitle: const Text('手绘贴纸风 · 站酷快乐体 (OFL)'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => showLicensePage(
                          context: context,
                          applicationName: '情侣空间',
                          applicationVersion: '1.4.0',
                          applicationLegalese:
                              '全局手绘贴纸风 UI；字体 站酷快乐体 ZCOOL KuaiLe（SIL OFL 1.1）。',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    '绑定后经情侣码频道同步：一起看片自动配对、对方 WiFi/电量/位置、自动报备、锁机截屏语音请求。App 使用统计与锁机截屏的系统级执行需对方在授权中心开启对应授权。',
                    style: TextStyle(color: subInk, fontSize: 12, height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
