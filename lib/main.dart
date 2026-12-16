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
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'sticker.dart';
import 'sync.dart';
import 'update.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Supabase.initialize(
      url: 'https://jduouhfpbcocthcgrvhd.supabase.co',
      anonKey: 'sb_publishable_8Bfuno5NA5yiZwVbQBU6Hw_3uJ10yg6',
    );
  } catch (_) {
    // 初始化失败不挡本地使用, 账号页会提示重试
  }
  runApp(const CoupleApp());
}

class CoupleApp extends StatelessWidget {
  const CoupleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aimely',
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
  // 身份与称呼: 男生/女生/不透露自由组合, 不默认男朋友/女朋友
  String myGender = 'secret'; // male / female / secret
  String partnerGender = ''; // 对方同步过来的身份, ''=未知
  String taCall = ''; // 我对 Ta 的称呼(自定义, 界面优先显示)
  String myCall = ''; // 希望 Ta 怎么称呼我(同步给对方)
  String partnerCallMe = ''; // Ta 对我的称呼(对方同步过来)
  static String genderLabel(String g) =>
      {'male': '男生', 'female': '女生', 'secret': '不透露'}[g] ?? '不透露';
  String get myGenderLabel => genderLabel(myGender);
  String get partnerGenderLabel =>
      partnerGender.isEmpty ? '未同步' : genderLabel(partnerGender);
  DateTime? startDay;
  bool loaded = false;
  String get displayMe => me.isEmpty ? '我' : me;
  String get displayTa => taCall.isNotEmpty ? taCall : (ta.isEmpty ? '另一半' : ta);
  bool get hasStartDay => startDay != null;
  // 配对码: myCode 随机生成发给另一半; coupleCode 是绑定后双方共用的频道码
  String myCode = '';
  String coupleCode = '';
  bool get bound => coupleCode.isNotEmpty;
  String get syncCode => bound ? coupleCode : myCode;
  String partnerPhone = '';
  // 邮箱账号 (Supabase Auth); 情侣码/身份/称呼存账号 metadata 跟账号走
  String accountEmail = '';
  bool get loggedIn => accountEmail.isNotEmpty;
  Timer? _accountSyncTimer;
  bool _welcomeEmailChecking = false;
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
  // ---- 会员 / 365双人打卡 / 积分 / 广告预留 ----
  int points = 0;
  int makeupCards = 0;
  String memberPlan = ''; // ''=免费版; month/quarter/year (仅服务端支付回调验真后写入)
  DateTime? memberUntil;
  bool get isMember =>
      memberPlan.isNotEmpty &&
      memberUntil != null &&
      memberUntil!.isAfter(DateTime.now());
  String get memberLabel => isMember
      ? '${{'month':'月卡','quarter':'季卡','year':'年卡'}[memberPlan] ?? '会员'} · 至 ${memberUntil!.year}-${memberUntil!.month}-${memberUntil!.day}'
      : '免费版';
  final Set<String> myCheckins = {};
  final Set<String> partnerCheckins = {};
  final Set<String> claimedMilestones = {};
  static String dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  String get todayKey => dayKey(DateTime.now());
  bool get checkedToday => myCheckins.contains(todayKey);
  bool get partnerCheckedToday => partnerCheckins.contains(todayKey);
  bool get bothCheckedToday => checkedToday && partnerCheckedToday;
  /// 双方都签到的连续天数 (今天没齐则从昨天往前数, 不清零展示)
  int get coupleStreak {
    var d = DateTime.now();
    if (!bothCheckedToday) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (myCheckins.contains(dayKey(d)) &&
        partnerCheckins.contains(dayKey(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }
  int get coupleCheckinDays =>
      myCheckins.intersection(partnerCheckins).length;
  static const milestones = <int,int>{7:70, 30:150, 100:300, 365:520};

  /// 今日签到: 本地记录 + 经情侣码同步给对方; 双方齐了发积分/里程碑
  String checkInToday() {
    if (checkedToday) return '今天已经签到啦';
    myCheckins.add(todayKey);
    points += isMember ? 10 : 5;
    SyncService.I.publishCheckin(todayKey);
    final msg = _settleCheckinRewards();
    notifyListeners(); save();
    return msg ?? '签到成功 +${isMember ? 10 : 5} 积分';
  }
  String? _settleCheckinRewards() {
    if (!bothCheckedToday) return null;
    // 双方齐签当日额外奖励只发一次 (用里程碑集合记日期)
    final tag = 'both-$todayKey';
    var gained = 0;
    if (!claimedMilestones.contains(tag)) {
      claimedMilestones.add(tag);
      gained += isMember ? 20 : 10;
    }
    for (final e in milestones.entries) {
      final k = 'ms-${e.key}';
      if (coupleStreak >= e.key && !claimedMilestones.contains(k)) {
        claimedMilestones.add(k);
        gained += e.value;
      }
    }
    if (gained > 0) {
      points += gained;
      return '双方都签到啦 +$gained 积分 · 连续 $coupleStreak 天';
    }
    return null;
  }
  /// 补签昨天: 会员免费 / 补签卡 / 50积分 (广告补签待广告联盟接入后开放)
  String makeupYesterday() {
    final y = dayKey(DateTime.now().subtract(const Duration(days: 1)));
    if (myCheckins.contains(y)) return '昨天已经签过啦';
    if (!isMember) {
      if (makeupCards > 0) { makeupCards--; }
      else if (points >= 50) { points -= 50; }
      else return '补签卡和积分都不够 (需50积分)';
    }
    myCheckins.add(y);
    SyncService.I.publishCheckin(y);
    _settleCheckinRewards();
    notifyListeners(); save();
    return '补签成功';
  }
  /// 520积分兑换: 先兑会员权益资格/抽奖资格, 不承诺现金 (奖池规则见活动页)
  String redeem520() {
    if (coupleStreak < 365 && coupleCheckinDays < 365) {
      return '还没满365天, 不能兑换';
    }
    if (points < 520) return '积分不够520';
    if (claimedMilestones.contains('redeem520')) return '已经兑换过啦';
    points -= 520;
    claimedMilestones.add('redeem520');
    notifyListeners(); save();
    return '已登记520兑换资格, 运营核对后发放会员/抽奖资格';
  }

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
    myGender = p.getString('myGender') ?? 'secret';
    partnerGender = p.getString('partnerGender') ?? '';
    taCall = p.getString('taCall') ?? '';
    myCall = p.getString('myCall') ?? '';
    partnerCallMe = p.getString('partnerCallMe') ?? '';
    checked.addAll(p.getStringList('checked') ?? []);
    points = p.getInt('points') ?? 0;
    makeupCards = p.getInt('makeupCards') ?? 0;
    memberPlan = p.getString('memberPlan') ?? '';
    final mu = p.getString('memberUntil');
    memberUntil = mu == null ? null : DateTime.tryParse(mu);
    myCheckins.addAll(p.getStringList('myCheckins') ?? []);
    partnerCheckins.addAll(p.getStringList('partnerCheckins') ?? []);
    claimedMilestones.addAll(p.getStringList('claimedMilestones') ?? []);
    todayDish = p.getString('dish');
    for (final k in toggles.keys.toList()) {
      toggles[k] = p.getBool('tg_$k') ?? toggles[k]!;
    }
    loaded = true;
    notifyListeners();
    _initAuth();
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
    await p.setString('myGender', myGender);
    await p.setString('partnerGender', partnerGender);
    await p.setString('taCall', taCall);
    await p.setString('myCall', myCall);
    await p.setString('partnerCallMe', partnerCallMe);
    await p.setStringList('checked', checked.toList());
    await p.setInt('points', points);
    await p.setInt('makeupCards', makeupCards);
    await p.setString('memberPlan', memberPlan);
    if (memberUntil != null) {
      await p.setString('memberUntil', memberUntil!.toIso8601String());
    } else {
      await p.remove('memberUntil');
    }
    await p.setStringList('myCheckins', myCheckins.toList());
    await p.setStringList('partnerCheckins', partnerCheckins.toList());
    await p.setStringList('claimedMilestones', claimedMilestones.toList());
    if (todayDish != null) await p.setString('dish', todayDish!);
    for (final e in toggles.entries) {
      await p.setBool('tg_${e.key}', e.value);
    }
    _syncToAccount();
  }

  SupabaseClient? get _sb {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  void _initAuth() {
    final sb = _sb;
    if (sb == null) return;
    accountEmail = sb.auth.currentUser?.email ?? '';
    sb.auth.onAuthStateChange.listen((data) {
      accountEmail = data.session?.user.email ?? '';
      if (data.session != null) {
        _restoreFromAccount(data.session!.user);
        _maybeSendWelcomeEmail(data.session!.user);
      }
      notifyListeners();
    });
    final u = sb.auth.currentUser;
    if (u != null) {
      _restoreFromAccount(u);
      _maybeSendWelcomeEmail(u);
    }
  }

  /// 首次登录成功后发一封注册欢迎邮件 (只发一次, metadata 标记)
  /// 服务端也会查标记并写回; 这里成功后再写一次兜底。失败静默, 下次登录重试。
  Future<void> _maybeSendWelcomeEmail(User u) async {
    if (_welcomeEmailChecking) return;
    if (u.userMetadata?['welcomeEmailSent'] == true) return;
    final sb = _sb;
    if (sb == null) return;
    _welcomeEmailChecking = true;
    try {
      final res = await sb.functions.invoke('welcome-email');
      final data = res.data;
      if (data is Map && data['ok'] == true) {
        try {
          await sb.auth.updateUser(UserAttributes(data: {
            'welcomeEmailSent': true,
          }));
        } catch (_) {}
      }
    } catch (_) {
      // 函数未部署/网络失败都不挡使用, 下次登录再试
    } finally {
      _welcomeEmailChecking = false;
    }
  }

  /// 登录后从账号恢复情侣码与身份称呼 (换手机不丢)
  void _restoreFromAccount(User u) {
    final m = u.userMetadata ?? {};
    var changed = false;
    void setStr(String key, void Function(String) f) {
      final v = (m[key] as String?)?.trim() ?? '';
      if (v.isNotEmpty) { f(v); changed = true; }
    }
    setStr('me', (v) => me = v);
    setStr('myGender', (v) => myGender = v);
    setStr('taCall', (v) => taCall = v);
    setStr('myCall', (v) => myCall = v);
    setStr('myCode', (v) => myCode = v);
    final cc = (m['coupleCode'] as String?)?.trim() ?? '';
    if (cc.isNotEmpty && cc != coupleCode) {
      coupleCode = cc;
      changed = true;
    }
    if (changed) {
      save();
      _startSync();
      publishProfile();
      notifyListeners();
    }
  }

  /// 本地资料变更后同步到账号 metadata (节流, 未登录跳过)
  void _syncToAccount() {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    _accountSyncTimer?.cancel();
    _accountSyncTimer = Timer(const Duration(seconds: 3), () async {
      try {
        await sb.auth.updateUser(UserAttributes(data: {
          'me': me,
          'myGender': myGender,
          'taCall': taCall,
          'myCall': myCall,
          'myCode': myCode,
          'coupleCode': coupleCode,
        }));
      } catch (_) {}
    });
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
      partnerCheckins.clear();
      partnerGender = '';
      partnerCallMe = '';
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

  /// 身份/称呼变更后经情侣码同步给对方
  void publishProfile() {
    if (!bound) return;
    SyncService.I.me = displayMe;
    SyncService.I.publishProfile(myGender, myCall, taCall);
  }

  void _startSync() {
    if (!bound) return;
    SyncService.I.statusProvider = () => {
          'gender': myGender,
          'callName': myCall,
          'taCall': taCall,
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
    SyncService.I.checkinProvider = () => myCheckins.toList();
    SyncService.I.onPartner = _onPartner;
    SyncService.I.start(coupleCode, displayMe);
    if (myCheckins.isNotEmpty) {
      SyncService.I.publishCheckinState(myCheckins.toList());
    }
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
    var profileChanged = false;
    final g = m['gender'] as String? ?? '';
    if (g.isNotEmpty && g != partnerGender) {
      partnerGender = g;
      profileChanged = true;
    }
    final pcm = (m['taCall'] as String?)?.trim() ?? '';
    if (pcm.isNotEmpty && pcm != partnerCallMe) {
      partnerCallMe = pcm;
      profileChanged = true;
    }
    if (profileChanged) save();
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
      case 'profile':
        break; // 身份/称呼已在上面解析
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
      case 'checkin':
        final d = m['date'] as String? ?? '';
        if (d.isNotEmpty && !partnerCheckins.contains(d)) {
          partnerCheckins.add(d);
          final msg = _settleCheckinRewards();
          timeline.add(ChatItem(
              msg ?? '$displayName 已签到打卡',
              mine: false, time: _hhmm(DateTime.now()), isReport: true));
          save();
        }
        break;
      case 'checkin_state':
        final ds = (m['dates'] as List?)?.map((e) => e.toString()) ?? [];
        partnerCheckins.addAll(ds);
        _settleCheckinRewards();
        save();
        break;
      case 'member':
        // 小程序收款成功后经情侣码 MQTT 同步（retain，离线重连也能收到）
        final plan = m['plan'] as String? ?? '';
        final until = DateTime.tryParse(m['memberUntil'] as String? ?? '');
        if (plan.isNotEmpty && until != null && until.isAfter(DateTime.now())) {
          memberPlan = plan;
          memberUntil = until;
          timeline.add(ChatItem('会员开通成功 · $memberLabel',
              mine: false, time: _hhmm(DateTime.now()), isReport: true));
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
      SyncService.I.publishReport('$displayMe 打开了 Aimely');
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkUpdate(context);
    });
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
          'checkin': const CheckinPage(),
          'member': const MemberPage(),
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

/// 身份选择: 男生 / 女生 / 不透露, 自由组合不预设
class GenderPicker extends StatelessWidget {
  const GenderPicker({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    const opts = [('male', '男生'), ('female', '女生'), ('secret', '不透露')];
    return Wrap(
      spacing: 10,
      children: [
        for (final (v, label) in opts)
          GestureDetector(
            onTap: () => onChanged(v),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: value == v ? pink : Colors.white,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                    color: value == v ? pink : pinkSoft, width: 2),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: value == v ? Colors.white : ink)),
            ),
          ),
      ],
    );
  }
}

// ---------- 新用户引导: 填自己的名字 ----------

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _nameCtrl = TextEditingController();
  final _taCallCtrl = TextEditingController();
  final _myCallCtrl = TextEditingController();
  String _gender = 'secret';
  DateTime? _startDay;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taCallCtrl.dispose();
    _myCallCtrl.dispose();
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
              const Text('欢迎来到 Aimely',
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
                    const SizedBox(height: 14),
                    const Text('你的身份',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 10),
                    GenderPicker(
                        value: _gender,
                        onChanged: (v) => setState(() => _gender = v)),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _taCallCtrl,
                      maxLength: 12,
                      decoration: cuteInput('你对 Ta 的称呼（可选，比如宝宝）'),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _myCallCtrl,
                      maxLength: 12,
                      decoration: cuteInput('希望 Ta 怎么称呼你（可选）'),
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
                            Store.I.myGender = _gender;
                            Store.I.taCall = _taCallCtrl.text.trim();
                            Store.I.myCall = _myCallCtrl.text.trim();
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
                                        ? '刚刚打开了 Aimely'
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
                  _CheckinHomeCard(),
                  const SizedBox(height: 14),
                  const AdSlot(placement: '首页信息流'),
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
                Icons.celebration_outlined,
                '365天双人打卡',
                '双方签到 · 满365天兑520积分',
                yellowSoft,
                yellow,
                () => push(context, const CheckinPage()),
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
              const AdSlot(placement: '发现页信息流'),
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
  final _taCallCtrl = TextEditingController();
  final _myCallCtrl = TextEditingController();
  String _gender = 'secret';

  @override
  void initState() {
    super.initState();
    _phoneCtrl.text = Store.I.partnerPhone;
    _meCtrl.text = Store.I.me;
    _taCtrl.text = Store.I.ta;
    _taCallCtrl.text = Store.I.taCall;
    _myCallCtrl.text = Store.I.myCall;
    _gender = Store.I.myGender;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _phoneCtrl.dispose();
    _meCtrl.dispose();
    _taCtrl.dispose();
    _taCallCtrl.dispose();
    _myCallCtrl.dispose();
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
                      Text(
                          '我是${s.myGenderLabel} · Ta 是${s.partnerGenderLabel}${s.partnerCallMe.isNotEmpty ? ' · Ta 称呼你为「${s.partnerCallMe}」' : ''}',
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
                    const Text('我们的名字、身份与称呼',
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
                    const SizedBox(height: 14),
                    const Text('我的身份',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 8),
                    GenderPicker(
                        value: _gender,
                        onChanged: (v) => setState(() => _gender = v)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                            child: TextField(
                                controller: _taCallCtrl,
                                maxLength: 12,
                                decoration: cuteInput('我对 Ta 的称呼'))),
                        const SizedBox(width: 10),
                        Expanded(
                            child: TextField(
                                controller: _myCallCtrl,
                                maxLength: 12,
                                decoration: cuteInput('希望 Ta 称呼我'))),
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
                          s.myGender = _gender;
                          s.taCall = _taCallCtrl.text.trim();
                          s.myCall = _myCallCtrl.text.trim();
                          s.partnerPhone = _phoneCtrl.text.trim();
                        });
                        if (s.bound) {
                          s.publishProfile();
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
          _row('App 使用记录', '在系统页给「Aimely」开「使用情况访问」，对方才能看到你的 App 统计。',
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

// ---------- 邮箱账号 (Supabase Auth, 验证码模式) ----------
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _timer?.cancel();
    super.dispose();
  }

  SupabaseClient? get _sb {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  String _err(Object e) {
    final m = e.toString();
    if (m.contains('expired') || m.contains('invalid')) {
      return '验证码不对或已过期，重新发一个';
    }
    if (m.contains('rate limit') || m.contains('over_email') ||
        m.contains('security purposes')) {
      return '发太频繁，稍等一会儿再试';
    }
    return '失败了，检查网络再试';
  }

  void _startCooldown() {
    _cooldown = 60;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() => _cooldown--);
      if (_cooldown <= 0) t.cancel();
    });
  }

  Future<void> _sendCode() async {
    final sb = _sb;
    if (sb == null) { toast(context, '账号服务没连上，检查网络'); return; }
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) { toast(context, '先填对邮箱'); return; }
    setState(() => _busy = true);
    try {
      await sb.auth.signInWithOtp(email: email);
      if (!mounted) return;
      setState(() => _codeSent = true);
      _startCooldown();
      toast(context, '验证码已发到邮箱，填 6 位数字');
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final sb = _sb;
    if (sb == null) { toast(context, '账号服务没连上，检查网络'); return; }
    final email = _emailCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    if (code.length != 6) { toast(context, '填邮箱里的 6 位验证码'); return; }
    setState(() => _busy = true);
    try {
      await sb.auth.verifyOTP(
          email: email, token: code, type: OtpType.email);
      if (!mounted) return;
      toast(context, '登录成功，情侣码与称呼已跟账号绑定');
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '账号与登录',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (s.loggedIn) ...[
                clayCard(
                  color: greenSoft,
                  child: Column(
                    children: [
                      const StickerIcon('hearts', size: 72),
                      const SizedBox(height: 8),
                      Text(s.accountEmail,
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      const SizedBox(height: 4),
                      Text(
                          '情侣码 ${s.coupleCode.isEmpty ? '未绑定' : s.coupleCode} · 我是${s.myGenderLabel} · 对 Ta 的称呼「${s.displayTa}」',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: subInk)),
                      const SizedBox(height: 6),
                      const Text('这些资料已跟账号绑定，换手机登录自动恢复',
                          style: TextStyle(color: subInk, fontSize: 12)),
                      const SizedBox(height: 14),
                      CuteButton(
                        secondary: true,
                        onPressed: () async {
                          await _sb?.auth.signOut();
                          if (context.mounted) toast(context, '已退出登录');
                        },
                        child: const Text('退出登录'),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                clayCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('邮箱验证码登录',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      const SizedBox(height: 6),
                      const Text('不用密码：填邮箱收 6 位验证码，输码即登录，新邮箱自动注册。登录后情侣码、身份与称呼跟账号绑定，换手机不丢。',
                          style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: cuteInput('邮箱'),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _codeCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              decoration: cuteInput('6 位验证码'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CuteButton(
                            secondary: true,
                            onPressed: (_busy || _cooldown > 0)
                                ? null
                                : _sendCode,
                            child: Text(_cooldown > 0
                                ? '${_cooldown}s 后重发'
                                : (_codeSent ? '重新发送' : '发送验证码')),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: CuteButton(
                          onPressed: _busy ? null : _verify,
                          icon: 'heart',
                          child: Text(_busy ? '处理中…' : '输码登录 / 注册'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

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
                  _MemberHomeCard(),
                  const SizedBox(height: 14),
                  CuteGroup(
                    children: [
                      CuteListTile(
                        leading: const StickerIcon('star', size: 52),
                        title: const Text('账号与登录'),
                        subtitle: Text(s.loggedIn
                            ? s.accountEmail
                            : '邮箱注册登录，情侣码跟账号走'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const AccountPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('hearts', size: 52),
                        title: const Text('双人绑定'),
                        subtitle: const Text('随机配对码、绑定状态'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const BindPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('star', size: 52),
                        title: const Text('会员中心'),
                        subtitle: Text(s.memberLabel),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const MemberPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('check', size: 52),
                        title: const Text('365天双人打卡'),
                        subtitle: Text('连续 ${s.coupleStreak} 天 · ${s.points} 积分'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const CheckinPage()),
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
                        title: const Text('检查更新'),
                        subtitle: const Text('当前版本 v$appVersion'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => checkUpdate(context, manual: true),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('star', size: 52),
                        title: const Text('关于与开源许可'),
                        subtitle: const Text('手绘贴纸风 · 站酷快乐体 (OFL)'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => showLicensePage(
                          context: context,
                          applicationName: 'Aimely',
                          applicationVersion: appVersion,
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

// ---------- 广告位预留 / 会员 / 365双人打卡 / 支付入口 ----------
// 广告: 未接广告联盟前 enabled=false, 只占位不展示假广告、不发假奖励。
// 接入时填穿山甲/优量汇 AppID 与广告位ID, 激励视频回调验真后才发补签卡/积分。
class AdConfig {
  static const bool enabled = false;
  static const String splashId = ''; // 开屏
  static const String feedId = ''; // 信息流
  static const String rewardedId = ''; // 激励视频(补签/抽奖)
}

class AdSlot extends StatelessWidget {
  const AdSlot({super.key, required this.placement});
  final String placement;
  @override
  Widget build(BuildContext context) {
    // 会员免广告
    if (Store.I.isMember) return const SizedBox.shrink();
    if (!AdConfig.enabled) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: pinkSoft, width: 2),
        ),
        child: Row(children: [
          const CuteTag(Text('广告')),
          const SizedBox(width: 10),
          Expanded(
            child: Text('$placement · 广告位预留（未接入广告联盟，不展示）',
                style: const TextStyle(color: subInk, fontSize: 12)),
          ),
        ]),
      );
    }
    return const SizedBox.shrink(); // 接入SDK后在此渲染真实广告
  }
}

class _CheckinHomeCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return clayCard(
      color: yellowSoft,
      onTap: () => push(context, const CheckinPage()),
      child: Row(children: [
        const StickerIcon('cake', size: 58),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('365天双人打卡',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
            Text(
              s.bound
                  ? '连续 ${s.coupleStreak} 天 · 我${s.checkedToday ? '已签' : '未签'} / Ta${s.partnerCheckedToday ? '已签' : '未签'} · ${s.points}积分'
                  : '绑定另一半后双方签到，满365天兑520积分',
              style: const TextStyle(color: subInk, fontSize: 12, height: 1.4),
            ),
          ]),
        ),
        CuteButton(
          onPressed: () {
            if (!s.bound) { push(context, const BindPage()); return; }
            toast(context, s.checkInToday());
          },
          child: Text(s.checkedToday ? '已签到' : '签到'),
        ),
      ]),
    );
  }
}

class _MemberHomeCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return clayCard(
      color: purpleSoft,
      onTap: () => push(context, const MemberPage()),
      child: Row(children: [
        const StickerIcon('star', size: 58),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.isMember ? '会员生效中' : '开通会员',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
            Text('${s.memberLabel} · 免广告 · 补签免费 · 积分双倍',
                style: const TextStyle(color: subInk, fontSize: 12)),
          ]),
        ),
        const StickerIcon('chevron', size: 26, bare: true),
      ]),
    );
  }
}

class CheckinPage extends StatelessWidget {
  const CheckinPage({super.key});
  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '365天双人打卡',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          final now = DateTime.now();
          final first = DateTime(now.year, now.month, 1);
          final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
          return ListView(padding: const EdgeInsets.all(16), children: [
            clayCard(
              color: pinkSoft,
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  _bigNum('${s.coupleStreak}', '连续双人天数'),
                  _bigNum('${s.coupleCheckinDays}', '累计双人天数'),
                  _bigNum('${s.points}', '积分'),
                ]),
                const SizedBox(height: 14),
                CuteProgressBar(value: s.coupleStreak / 365),
                const SizedBox(height: 8),
                Text('距365天还差 ${365 - s.coupleStreak > 0 ? 365 - s.coupleStreak : 0} 天 · 补签卡 ${s.makeupCards} 张',
                    style: const TextStyle(color: subInk, fontSize: 12)),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Column(children: [
                    CuteAvatar(name: s.me.isEmpty ? '我' : s.me, blue: true),
                    const SizedBox(height: 6),
                    Text(s.checkedToday ? '我已签到' : '我未签到',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: ink)),
                  ])),
                  const StickerIcon('heart', size: 40, bare: true),
                  Expanded(child: Column(children: [
                    CuteAvatar(name: s.ta.isEmpty ? '?' : s.ta),
                    const SizedBox(height: 6),
                    Text(!s.bound ? '未绑定' : (s.partnerCheckedToday ? 'Ta已签到' : 'Ta未签到'),
                        style: const TextStyle(fontWeight: FontWeight.w800, color: ink)),
                  ])),
                ]),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CuteButton(
                    onPressed: () {
                      if (!s.bound) { push(context, const BindPage()); return; }
                      toast(context, s.checkInToday());
                    },
                    icon: 'heart',
                    child: Text(s.checkedToday ? '今天已签到' : '今日签到'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: CuteButton(
                    secondary: true,
                    onPressed: () => toast(context, s.makeupYesterday()),
                    child: Text(s.isMember ? '补签昨天(会员免费)' : '补签昨天(卡/50积分)'),
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: CuteButton(
                    secondary: true,
                    onPressed: () => toast(context,
                        AdConfig.enabled ? '正在加载激励视频' : '激励视频广告未接入，接入后看广告得补签卡'),
                    child: const Text('看广告得补签卡'),
                  )),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${now.year}年${now.month}月打卡日历',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 6),
              const Text('粉=双方都签 · 黄=只有一方签', style: TextStyle(color: subInk, fontSize: 12)),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 7, shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 6, crossAxisSpacing: 6,
                children: [
                  for (var d = 1; d <= daysInMonth; d++)
                    Builder(builder: (_) {
                      final k = Store.dayKey(DateTime(first.year, first.month, d));
                      final mine = s.myCheckins.contains(k);
                      final ta = s.partnerCheckins.contains(k);
                      final bg = mine && ta ? cutePink : (mine || ta ? yellowSoft : Colors.white);
                      return Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: bg, shape: BoxShape.circle,
                          border: Border.all(color: pinkSoft, width: 2),
                        ),
                        child: Text('$d',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: mine && ta ? Colors.white : ink)),
                      );
                    }),
                ],
              ),
            ])),
            const SizedBox(height: 14),
            clayCard(color: yellowSoft, child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('里程碑奖励',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 8),
              for (final e in Store.milestones.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    StickerIcon(s.claimedMilestones.contains('ms-${e.key}') ? 'check' : 'star',
                        size: 30, bare: true),
                    const SizedBox(width: 8),
                    Expanded(child: Text('连续${e.key}天 +${e.value}积分',
                        style: const TextStyle(color: ink))),
                    CuteTag(Text(s.claimedMilestones.contains('ms-${e.key}') ? '已发放' : '未达成')),
                  ]),
                ),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: CuteButton(
                onPressed: () => toast(context, s.redeem520()),
                child: const Text('满365天兑换520积分'),
              )),
            ])),
            const SizedBox(height: 14),
            const AdSlot(placement: '打卡页信息流'),
            const SizedBox(height: 14),
            const Text(
              '活动规则：双方每天都签到才计连续天数；断签可用补签卡/积分/会员免费补昨天。'
              '满365天可兑换520积分，用于兑换会员时长或抽奖资格；积分不是现金，不承诺必得现金奖励。'
              '奖池与兑换由广告、会员等运营收入覆盖，具体兑换以运营核对与当期规则为准。'
              '刷签、改系统时间等作弊行为取消资格。',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.6),
            ),
          ]);
        },
      ),
    );
  }
  Widget _bigNum(String v, String label) => Column(children: [
        Text(v, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: ink)),
        Text(label, style: const TextStyle(color: subInk, fontSize: 12)),
      ]);
}

class MemberPage extends StatefulWidget {
  const MemberPage({super.key});
  @override
  State<MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<MemberPage> {
  String _plan = 'quarter';
  final _redeemCtrl = TextEditingController();
  bool _redeeming = false;

  @override
  void dispose() {
    _redeemCtrl.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    final code = _redeemCtrl.text.trim();
    if (code.isEmpty) {
      _payDialog('兑换码', '先输入兑换码再点兑换哦。');
      return;
    }
    if (!Store.I.loggedIn) {
      _payDialog('兑换码', '请先到「我的 → 账号与登录」用邮箱验证码登录，再回来兑换。');
      return;
    }
    if (!Store.I.bound) {
      _payDialog('兑换码', '请先绑定另一半，会员是开通给你们两个人的。');
      return;
    }
    setState(() => _redeeming = true);
    try {
      final res = await Supabase.instance.client.functions.invoke(
        'redeem-code',
        body: {'code': code, 'coupleCode': Store.I.coupleCode},
      );
      final data = res.data as Map<String, dynamic>?;
      if (data?['ok'] == true) {
        final plan = data!['plan'] as String? ?? 'month';
        final until = DateTime.tryParse(data['memberUntil'] as String? ?? '');
        if (until != null) {
          Store.I.memberPlan = plan;
          Store.I.memberUntil = until;
          await Store.I.save();
          SyncService.I.publish({
            'type': 'member',
            'plan': plan,
            'memberUntil': until.toIso8601String(),
          });
        }
        _redeemCtrl.clear();
        if (mounted) {
          _payDialog('兑换成功', '${data['message'] ?? '会员已开通'}，你们两个人都生效啦。');
        }
      } else if (mounted) {
        _payDialog('兑换码', '${data?['message'] ?? '兑换失败，稍后再试'}');
      }
    } catch (_) {
      if (mounted) _payDialog('兑换码', '兑换失败，检查网络后稍后再试。');
    } finally {
      if (mounted) setState(() => _redeeming = false);
    }
  }
  static const _plans = <String, (String, String, String)>{
    'month': ('月卡', '¥12', '30天'),
    'quarter': ('季卡', '¥30', '90天 · 约¥10/月'),
    'year': ('年卡', '¥98', '365天 · 约¥8.2/月'),
  };

  // 支付宝 App 支付可配置接入骨架：签约通过后构建时注入
  // --dart-define=ALIPAY_APP_ID=<开放平台移动应用APPID>
  // --dart-define=ALIPAY_ORDER_API=<服务端下单接口, 返回签名后订单串>
  // 私钥只放服务端, 绝不进 App。未配置时只弹框说明, 不假扣款假开通。
  static const _alipayAppId = String.fromEnvironment('ALIPAY_APP_ID');
  static const _alipayOrderApi = String.fromEnvironment('ALIPAY_ORDER_API');

  Future<void> _pay(String channel) async {
    final plan = _plans[_plan]!;
    if (channel != '微信') {
      if (_alipayAppId.isEmpty || _alipayOrderApi.isEmpty) {
        _payDialog(
          '支付宝支付 · ${plan.$1} ${plan.$2}',
          '支付宝App支付签约中，签约通过填入APPID后开通。\n\n'
          '现在可以先用微信支付开通；本次不会扣款，也不会开通会员。',
        );
      } else {
        // 已配置 APPID 与下单接口后, 在此接支付宝 SDK:
        // POST _alipayOrderApi {plan, coupleCode} -> 服务端签名订单串
        // -> SDK 调起支付宝 -> 服务端异步回调验真后开通会员并同步。
        _payDialog(
          '支付宝支付 · ${plan.$1} ${plan.$2}',
          '支付宝已配置 APPID，待接入支付宝 SDK 调起支付。\n\n'
          '本次不会扣款，也不会开通会员；现在可以先用微信支付开通。',
        );
      }
      return;
    }
    // 明文 URL Scheme 拉起收款小程序（免微信开放平台移动应用认证）：
    // 前提是收款小程序已正式发布，且已在 MP 平台声明明文 Scheme
    // 拉起页面 pages/order/order。query 里带情侣码与套餐，订单页自动预填。
    final query = Uri.encodeQueryComponent(
        'coupleCode=${Store.I.syncCode}&plan=$_plan');
    final uri = Uri.parse(
        'weixin://dl/business/?appid=wxdeba6931130eaed3'
        '&path=pages/order/order&query=$query');
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched && mounted) {
      _payDialog(
        '微信支付 · ${plan.$1} ${plan.$2}',
        '没能拉起微信收款小程序。\n\n'
        '请确认：①本机已安装微信；②收款小程序已正式发布并声明明文 '
        'Scheme 拉起（发布前此按钮不会生效）。\n\n'
        '本次没有扣款，也没有开通会员。',
      );
    }
  }

  void _payDialog(String title, String body) {
    showDialog<void>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        title: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w900, color: ink)),
        content: Text(body,
            style: const TextStyle(color: subInk, height: 1.55)),
        actions: [
          CuteButton(
              secondary: true,
              onPressed: () => Navigator.of(dctx).pop(),
              child: const Text('知道了')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '会员中心',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(padding: const EdgeInsets.all(16), children: [
            clayCard(color: purpleSoft, child: Row(children: [
              const StickerIcon('star', size: 62),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.isMember ? '会员生效中' : '免费版',
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: ink)),
                Text(s.memberLabel, style: const TextStyle(color: subInk)),
                Text('积分 ${s.points} · 补签卡 ${s.makeupCards}',
                    style: const TextStyle(color: subInk, fontSize: 12)),
              ])),
            ])),
            const SizedBox(height: 14),
            clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('会员权益',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 10),
              for (final t in const [
                '免广告（开屏/信息流/激励位）',
                '365打卡补签免费、签到积分双倍',
                '专属主题与贴纸（后续版本陆续开放）',
                '定位轨迹更长回放（后端接入后开放）',
                '一起看片优先同步通道（后端接入后开放）',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    const StickerIcon('check', size: 28, bare: true),
                    const SizedBox(width: 8),
                    Expanded(child: Text(t, style: const TextStyle(color: ink))),
                  ]),
                ),
            ])),
            const SizedBox(height: 14),
            Row(children: [
              for (final e in _plans.entries) ...[
                Expanded(child: GestureDetector(
                  onTap: () => setState(() => _plan = e.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
                    decoration: BoxDecoration(
                      color: _plan == e.key ? pinkSoft : Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                          color: _plan == e.key ? cutePink : pinkSoft, width: 2.5),
                    ),
                    child: Column(children: [
                      Text(e.value.$1,
                          style: const TextStyle(fontWeight: FontWeight.w900, color: ink)),
                      Text(e.value.$2,
                          style: const TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w900, color: ink)),
                      Text(e.value.$3,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: subInk, fontSize: 11)),
                    ]),
                  ),
                )),
                if (e.key != 'year') const SizedBox(width: 10),
              ],
            ]),
            const SizedBox(height: 16),
            SizedBox(width: double.infinity, child: CuteButton(
              onPressed: () => _pay('微信'),
              child: const Text('微信支付开通'),
            )),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: CuteButton(
              secondary: true,
              onPressed: () => _pay('支付宝'),
              child: const Text('支付宝开通'),
            )),
            const SizedBox(height: 14),
            clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('兑换码开通',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 4),
              const Text('有兑换码？输进来直接开通会员，两个人一起生效。',
                  style: TextStyle(color: subInk, fontSize: 12)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(
                  controller: _redeemCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    hintText: '输入兑换码',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(16))),
                    isDense: true,
                  ),
                )),
                const SizedBox(width: 10),
                CuteButton(
                  onPressed: _redeeming ? null : _redeem,
                  child: Text(_redeeming ? '兑换中…' : '兑换'),
                ),
              ]),
            ])),
            const SizedBox(height: 14),
            const Text(
              '收款说明：点「微信支付开通」会拉起微信收款小程序，在小程序里完成微信支付，'
              '会员费经微信支付商户号结算到经营者结算账户（费率以签约类目为准）。'
              '情侣码与所选套餐会自动带过去，付完切回 App，会员自动同步到你们的 Aimely；'
              '开通以服务端支付回调验真为准。收款小程序正式发布后此按钮才生效，'
              '未发布前点击不会扣款、不会开通。支付宝App支付签约中，签约通过填入APPID后开通。'
              '价格为当前定价方案，正式售卖前可在后台调整。',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.6),
            ),
          ]);
        },
      ),
    );
  }
}
