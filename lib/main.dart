// 情侣空间 — 公开使用的双人空间 App
// UI: 手绘贴纸风全局 (粗描边贴纸图标+奶油粉卡片+胶囊导航, 见 sticker.dart)
//     字体 站酷快乐体 ZCOOL KuaiLe (OFL); 底层组件曾用 clay_ui/Hux, 现已全局换贴纸风
// 功能: 定位轨迹 / 自动报备 / 在线点菜 / 心动日常 / 纪念日 / 锁屏状态 /
//       一键锁机 / 实时截屏 / 实时语音 / 一起看片 / 紧急联系 / 双人绑定
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sticker.dart';
import 'watch.dart';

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
      home: const Shell(),
    );
  }
}

/// 全局状态（本地持久化；双人同步需接后端，见「我的」页说明）
class Store extends ChangeNotifier {
  Store._();
  static final Store I = Store._();

  String me = '东东';
  String ta = '亮亮';
  DateTime startDay = DateTime(2026, 9, 25);
  bool bound = true;
  String syncCode = '520 1314';
  final Map<String, bool> toggles = {
    '定位共享': true,
    '自动报备': true,
    'App 使用记录': true,
    '屏幕共享': false,
    '纪念日每天提醒': true,
    '开屏显示天数': true,
  };
  final Set<String> checked = {};
  final List<String> messages = [];
  String? todayDish;
  final Map<String, int> votes = {};

  int get days => DateTime.now().difference(startDay).inDays + 1;
  int get to100 => ((days ~/ 100) + 1) * 100 - days;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    me = p.getString('me') ?? me;
    ta = p.getString('ta') ?? ta;
    checked.addAll(p.getStringList('checked') ?? []);
    todayDish = p.getString('dish');
    for (final k in toggles.keys.toList()) {
      toggles[k] = p.getBool('tg_$k') ?? toggles[k]!;
    }
    notifyListeners();
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('me', me);
    await p.setString('ta', ta);
    await p.setStringList('checked', checked.toList());
    if (todayDish != null) await p.setString('dish', todayDish!);
    for (final e in toggles.entries) {
      await p.setBool('tg_${e.key}', e.value);
    }
  }

  void update(VoidCallback fn) {
    fn();
    notifyListeners();
    save();
  }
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
  }

  @override
  Widget build(BuildContext context) {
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
            pageTitle('我们的空间', '相距 286 km · 巴林左旗 ↔ 兴安盟'),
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
                                '${s.me} 和 ${s.ta} 在一起',
                                style: const TextStyle(color: subInk),
                              ),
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
                                    padding: EdgeInsets.only(bottom: 6, left: 4),
                                    child: Text('天'),
                                  ),
                                  const SizedBox(width: 10),
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: CuteTag(
                                      Text('距 ${s.days + s.to100} 天还有 ${s.to100} 天'),
                                    ),
                                  ),
                                ],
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
                            CuteAvatar(name: s.ta),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.ta,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: ink,
                                    ),
                                  ),
                                  const Text(
                                    '刚刚打开了情侣空间 · 兴安盟',
                                    style: TextStyle(color: subInk, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            CuteTag(const Text('在线')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _Stat(Icons.directions_walk, '9,732', '今日步数'),
                            _Stat(Icons.battery_charging_full, '84%', '充电中'),
                            _Stat(Icons.wifi, '家里 WiFi', '已连接'),
                            _Stat(Icons.wb_sunny_outlined, '晴 -6°', '兴安盟'),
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
                  // 今日停留 + 运动
                  clayCard(
                    onTap: () => push(context, const TrackPage()),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '今日停留 · 3 个地方',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _stay('家', '07:12 – 08:03'),
                              _stay('学校', '08:21 – 17:40'),
                              _stay('超市', '18:05 – 18:32', last: true),
                            ],
                          ),
                        ),
                        CuteRing(value: 0.78, size: 104, color: green,
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '9,732',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                              Text(
                                '步 · 389 千卡',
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

  Widget _stay(String place, String time, {bool last = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Column(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: const BoxDecoration(
                color: pink,
                shape: BoxShape.circle,
              ),
            ),
            if (!last)
              Container(width: 2, height: 14, color: pinkSoft),
          ],
        ),
        const SizedBox(width: 10),
        Text(place, style: const TextStyle(color: ink, fontWeight: FontWeight.w600)),
        const SizedBox(width: 8),
        Text(time, style: const TextStyle(color: subInk, fontSize: 12)),
      ],
    ),
  );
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

class _Bubble {
  const _Bubble(this.text, {this.mine = false, this.time = '', this.icon});
  final String text;
  final bool mine;
  final String time;
  final IconData? icon;
}

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  late final List<_Bubble> _items = [
    const _Bubble('Ta 起床了', time: '07:12', icon: Icons.wb_sunny_outlined),
    const _Bubble('Ta 打开了心动日常', time: '07:15', icon: Icons.favorite_border),
    const _Bubble('Ta 连接了家里的 WiFi', time: '07:16', icon: Icons.wifi),
    const _Bubble('Ta 出门了，正在前往学校', time: '08:03', icon: Icons.directions_walk),
    const _Bubble('Ta 到达学校', time: '08:21', icon: Icons.location_on_outlined),
    const _Bubble('早呀，今天也要好好吃饭', mine: true, time: '08:25'),
    const _Bubble('知道啦，你也是', time: '08:26'),
    const _Bubble('Ta 打开了微信', time: '12:30', icon: Icons.chat_bubble_outline),
    const _Bubble('Ta 手机开始充电（84%）', time: '13:02', icon: Icons.battery_charging_full),
    const _Bubble('Ta 连续使用手机 406 分钟', time: '18:40', icon: Icons.phone_android_outlined),
    const _Bubble('Ta 解锁了屏幕', time: '19:05', icon: Icons.lock_open_outlined),
  ];
  bool _typing = false;

  void _send() {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    setState(() {
      _items.add(_Bubble(t, mine: true, time: '刚刚'));
      _ctrl.clear();
      _typing = true;
    });
    _toBottom();
    Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      setState(() {
        _typing = false;
        _items.add(const _Bubble('收到啦，想你', time: '刚刚'));
      });
      _toBottom();
    });
  }

  void _simulate() {
    const pool = [
      _Bubble('Ta 打开了抖音', time: '刚刚', icon: Icons.music_note_outlined),
      _Bubble('Ta 连接了移动数据', time: '刚刚', icon: Icons.signal_cellular_alt),
      _Bubble('Ta 到达超市', time: '刚刚', icon: Icons.shopping_bag_outlined),
      _Bubble('Ta 有一通去电记录', time: '刚刚', icon: Icons.call_outlined),
    ];
    setState(() => _items.add(pool[Random().nextInt(pool.length)]));
    _toBottom();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        pageTitle('自动报备', '双方同意开启 · 打开应用、到达离开、充电都会报备'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: CuteButton(
                  onPressed: _simulate,
                  icon: 'bolt',
                  child: const Text('模拟一条报备'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: _items.length + (_typing ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == _items.length) {
                return const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('对方正在输入…', style: TextStyle(color: subInk, fontSize: 12)),
                );
              }
              final b = _items[i];
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutBack,
                builder: (_, v, child) => Opacity(
                  opacity: v.clamp(0, 1),
                  child: Transform.translate(
                    offset: Offset(0, 14 * (1 - v)),
                    child: child,
                  ),
                ),
                child: Align(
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
                          : (b.icon != null ? const Color(0xFFFFF7E3) : Colors.white),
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
                        if (b.icon != null) ...[
                          StickerIcon(stickerKindFor(b.icon!), size: 30, bare: true),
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
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  decoration: cuteInput('和 Ta 说点什么…'),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 10),
              CuteButton(
                onPressed: _send,
                icon: 'send',
                child: const Text('发送'),
              ),
            ],
          ),
        ),
      ],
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
                '随机抽菜 · 双人投票定菜单',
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
                '同房间同步播放 · 弹幕聊天',
                pinkSoft,
                pink,
                () => push(
                  context,
                  WatchPage(
                    me: Store.I.me,
                    ta: Store.I.ta,
                    defaultRoom: Store.I.syncCode.replaceAll(' ', ''),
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
              '双人投票',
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
  final List<String> _notes = ['今天的晚霞很好看，想和你一起看', '记得多喝水'];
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
                            '在一起 ${Store.I.days} 天',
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
                '双人留言',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
              ),
              const SizedBox(height: 10),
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
                      '${s.me} 和 ${s.ta}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: ink),
                    ),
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
                      '相识于 ${s.startDay.year}-${s.startDay.month}-${s.startDay.day}',
                      style: const TextStyle(color: subInk),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              CuteGroup(
                children: [
                  CuteListTile(
                    title: Text('${s.days + s.to100} 天纪念日'),
                    subtitle: Text('还有 ${s.to100} 天'),
                    trailing: CuteTag(const Text('倒数中')),
                  ),
                  const CuteListTile(
                    title: Text('一周年'),
                    subtitle: Text('还有 283 天'),
                  ),
                  const CuteListTile(
                    title: Text('Ta 的生日'),
                    subtitle: Text('点这里设置日期'),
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
                  Positioned(left: 70, top: 190, child: _pin(Store.I.me, blue)),
                  Positioned(right: 60, top: 70, child: _pin(Store.I.ta, pink)),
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
                          '相距 286 km · 在一起 ${Store.I.days} 天',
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
                  '${Store.I.ta} · 兴安盟',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
                ),
                const SizedBox(height: 6),
                const Text(
                  '停留 2 小时 14 分 · 电量 84% 充电中 · 家里 WiFi',
                  style: TextStyle(color: subInk),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: CuteButton(
                        onPressed: () => toast(context, '已打开导航去找 Ta（演示）'),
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
            '说明：当前为演示数据。真定位需双方授权后台定位并接后端同步。',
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
    const stops = [
      ('家', '07:12 – 08:03', '51 分钟'),
      ('学校', '08:21 – 17:40', '9 小时 19 分'),
      ('超市', '18:05 – 18:32', '27 分钟'),
      ('家', '18:50 – 现在', '进行中'),
    ];
    return SubPage(
      title: '定位轨迹',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: SizedBox(
              height: 260,
              child: Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: _MapPainter())),
                  Positioned(left: 60, top: 130, child: _pin('学校', blue)),
                  Positioned(right: 70, top: 50, child: _pin('家', pink)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          clayCard(
            child: Row(
              children: [
                CuteRing(value: 0.78, size: 96, color: green,
                  child: const Text(
                    '9,732\n步',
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
                      Text('389 千卡 · 6.4 km · 活动 52 分钟', style: TextStyle(color: subInk)),
                      SizedBox(height: 10),
                      Text('近 7 天轨迹回放', style: TextStyle(color: pink, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          CuteGroup(
            header: const Text('今日停留'),
            children: [
              for (final s in stops)
                CuteListTile(
                  title: Text(s.$1),
                  subtitle: Text(s.$2),
                  trailing: CuteTag(Text(s.$3)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------- Ta 的手机 ----------

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    const apps = [
      ('微信', 0.82, '3 小时 12 分', green),
      ('抖音', 0.64, '2 小时 28 分', ink),
      ('心动日常', 0.45, '1 小时 44 分', pink),
      ('快手', 0.3, '1 小时 08 分', yellow),
      ('情侣空间', 0.18, '42 分钟', purple),
    ];
    return SubPage(
      title: 'Ta 的手机',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(child: _bigStat('6 小时 46 分', '屏幕时间')),
              const SizedBox(width: 12),
              Expanded(child: _bigStat('58 次', '解锁次数')),
              const SizedBox(width: 12),
              Expanded(child: _bigStat('7 小时 12 分', '昨夜睡眠')),
            ],
          ),
          const SizedBox(height: 14),
          clayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'App 使用统计',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink),
                ),
                const SizedBox(height: 14),
                for (final a in apps) ...[
                  Row(
                    children: [
                      Expanded(child: Text(a.$1, style: const TextStyle(color: ink, fontWeight: FontWeight.w600))),
                      Text(a.$3, style: const TextStyle(color: subInk, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  CuteProgressBar(value: a.$2, color: a.$4),
                  const SizedBox(height: 14),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          clayCard(
            color: purpleSoft,
            child: const Row(
              children: [
                StickerIcon('moon', size: 54),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('晚睡提醒 · Ta 昨晚 00:47 才睡',
                          style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
                      SizedBox(height: 4),
                      Text('连续使用手机超过 2 小时会自动提醒对方休息。',
                          style: TextStyle(color: subInk, fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '说明：真数据需对方在系统设置里授权「使用情况访问」并同步。',
            style: TextStyle(color: subInk, fontSize: 12),
          ),
        ],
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
              '对方同意开启后，Ta 的手机将锁定 10 分钟。演示版只发提醒。',
              '发送',
              () => toast(context, '已发送锁机提醒（演示）'),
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
              '需对方在系统弹窗里同意录屏。演示版展示占位画面。',
              '请求',
              () => toast(context, '已请求截屏授权（演示）'),
            ),
          ),
          _tool(
            Icons.mic_none_outlined,
            '实时语音',
            '不用打字，按住就聊',
            greenSoft,
            green,
            () => toast(context, '语音通道准备中（演示）'),
          ),
          _tool(
            Icons.movie_outlined,
            '一起看片',
            '同房间同步播放 · 弹幕聊天',
            pinkSoft,
            pink,
            () => push(
              context,
              WatchPage(
                me: Store.I.me,
                ta: Store.I.ta,
                defaultRoom: Store.I.syncCode.replaceAll(' ', ''),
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
              '将以最大音量呼叫 Ta，静音也能响。演示版不真拨号。',
              '呼叫',
              () => toast(context, '正在紧急呼叫 Ta（演示）'),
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
                '${now.month}月${now.day}日 · 在一起 ${Store.I.days} 天',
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
                        CuteAvatar(name: Store.I.ta),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '${Store.I.ta} · 兴安盟 · 相距 286 km',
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
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _LockStat(Icons.directions_walk, '9,732 步'),
                        _LockStat(Icons.battery_charging_full, '84%'),
                        _LockStat(Icons.wifi, '家里 WiFi'),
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

class BindPage extends StatelessWidget {
  const BindPage({super.key});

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
              clayCard(
                color: yellowSoft,
                child: Column(
                  children: [
                    const Text('空间同步码', style: TextStyle(color: subInk)),
                    const SizedBox(height: 8),
                    Text(
                      s.syncCode,
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 4,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.bound ? '已与 ${s.ta} 绑定' : '把同步码发给另一半输入即可绑定',
                      style: const TextStyle(color: subInk),
                    ),
                    const SizedBox(height: 14),
                    CuteButton(
                      onPressed: () => toast(context, '邀请链接已复制（演示）'),
                      icon: 'share',
                      child: const Text('邀请另一半'),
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
              const Text(
                '公开使用说明：任何人下载后用同步码即可绑定自己的另一半；定位、报备、App 记录都需双方主动授权，随时可关。',
                style: TextStyle(color: subInk, fontSize: 12, height: 1.5),
              ),
            ],
          );
        },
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
                        CuteAvatar(name: s.me, blue: true),
                        const SizedBox(width: 6),
                        const StickerIcon('heart', size: 26, bare: true),
                        const SizedBox(width: 6),
                        CuteAvatar(name: s.ta),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${s.me} 和 ${s.ta}',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                              Text(
                                '在一起 ${s.days} 天 · 同步码 ${s.syncCode}',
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
                        subtitle: const Text('同步码、权限开关'),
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
                        leading: const StickerIcon('star', size: 52),
                        title: const Text('关于与开源许可'),
                        subtitle: const Text('手绘贴纸风 · 站酷快乐体 (OFL)'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => showLicensePage(
                          context: context,
                          applicationName: '情侣空间',
                          applicationVersion: '1.2.0',
                          applicationLegalese:
                              '全局手绘贴纸风 UI；字体 站酷快乐体 ZCOOL KuaiLe（SIL OFL 1.1）。',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    '当前版本为本地演示数据：界面与交互可真用；双人同步、真定位、自动报备、App 统计、锁机截屏需接后端并经双方系统授权后开通。',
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
