// 情侣空间 — 公开使用的双人空间 App
// UI: 手绘贴纸风全局 (粗描边贴纸图标+奶油粉卡片+胶囊导航, 见 sticker.dart)
//     字体 站酷快乐体 ZCOOL KuaiLe (OFL); 底层组件曾用 clay_ui/Hux, 现已全局换贴纸风
// 功能: 定位轨迹 / 步数天气 / 自动报备 / 在线点菜 / 心动日常 / 纪念日 /
//       一起看片 / 情侣相册 / 100件小事 / 双人绑定
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:android_intent_plus/android_intent.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'photo_store.dart';
import 'sticker.dart';
import 'amap_config.dart';
import 'amap_view.dart';
import 'sync.dart';
import 'update.dart';
import 'keep_alive.dart';
import 'watch.dart';
import 'customer_service.dart';
import 'device_bridge.dart';
import 'qq_login.dart';

final navKey = GlobalKey<NavigatorState>();

const aimelyHomeUrl = 'https://jovial-cactus-2150ff.netlify.app/';
// 邀请文案不用短链: 微信/QQ 内置浏览器常拦 is.gd 短链跳转, 国内也慢。
// 改发主页直达地址, 并提示打不开复制到浏览器打开。
const aimelyInviteUrl =
    'https://jovial-cactus-2150ff.netlify.app/';
const aimelyDownloadUrl = aimelyHomeUrl;

const cream = Color(0xFFFFF6F8);
Color get ink => cuteInk;
Color get subInk => cuteSub;
Color get pink => cutePink;
Color get pinkSoft => cutePinkSoft;
// 辅助色全部走主题调色板(色相随主题旋转), 不再写死黄紫绿蓝
Color get yellowSoft => cuteYellowSoft;
Color get yellow => cuteYellowDeep;
Color get purpleSoft => cutePurpleSoft;
Color get purple => cutePurpleDeep;
Color get greenSoft => cuteGreenSoft;
Color get green => cuteGreenDeep;
Color get blueSoft => cuteBlueSoft;
Color get blue => cuteBlueDeep;


// ---------- 成就系统(原称号改成就, 不佩戴不挂名字旁) ----------
class CoupleTitleDef {
  const CoupleTitleDef(this.id,this.name,this.icon,this.category,this.unlock,this.color);
  final String id,name,icon,category,unlock; final Color color;
}
const coupleTitleCatalog = <CoupleTitleDef>[
  CoupleTitleDef('checkin7','初心萌芽','sunrise','打卡','连续双人打卡 7 天',Color(0xFF3FA97C)),
  CoupleTitleDef('checkin30','月月陪伴','calendar','打卡','连续双人打卡 30 天',Color(0xFFF06A93)),
  CoupleTitleDef('checkin100','百日心动','hearts','打卡','连续双人打卡 100 天',Color(0xFFE5486C)),
  CoupleTitleDef('checkin365','岁岁年年','rings','打卡','连续双人打卡 365 天',Color(0xFF8B7BD8)),
  CoupleTitleDef('chat','深夜歌友','moon','互动','累计聊天消息 100 条',Color(0xFF4A90D9)),
  CoupleTitleDef('watch','同屏观影员','movie','互动','一起看片任务完成 1 次',Color(0xFF8B7BD8)),
  CoupleTitleDef('guardian','定位守护者','pin','互动','双方开启定位共享',Color(0xFF2AA8B5)),
  CoupleTitleDef('album','时光收藏家','photo','互动','情侣相册上传 20 张',Color(0xFFF08A4B)),
  CoupleTitleDef('todo','小事合伙人','target','互动','完成 20 件情侣小事',Color(0xFF3FA97C)),
  CoupleTitleDef('diary','心事记录员','book','互动','写下 10 篇双人日记',Color(0xFFB56576)),
  CoupleTitleDef('wish','愿望播种者','star','互动','许下 10 个共同愿望',Color(0xFFE0A81C)),
  CoupleTitleDef('days100','百日纪念','cake','互动','在一起满 100 天',Color(0xFFF28BB4)),
  CoupleTitleDef('luck1','幸运星','star','抽奖限定','转盘抽中成就徽章',Color(0xFFE0A81C)),
  CoupleTitleDef('luck2','心动锦鲤','rainbow','抽奖限定','成就徽章升到 Lv.3',Color(0xFFF06A93)),
  CoupleTitleDef('luck3','天生一对','rings','抽奖限定','成就徽章升到 Lv.5',Color(0xFFE5486C)),
  CoupleTitleDef('luck4','白头偕老','hug','抽奖限定','成就徽章升到 Lv.6',Color(0xFF8B7BD8)),
  CoupleTitleDef('plus1','Plus 守护者','shield','会员专属','Aimely Plus 生效中',Color(0xFF4A90D9)),
  CoupleTitleDef('plus2','四季同行','rainbow','会员专属','开通 Aimely 四季',Color(0xFF3FA97C)),
  CoupleTitleDef('plus3','心动季限定','crown','会员专属','开通 Aimely 心动季',Color(0xFFE0A81C)),
  CoupleTitleDef('plus4','初心月限定','heart','会员专属','开通 Aimely 初心月',Color(0xFFF06A93)),
];

// 情侣成就(靠双人数据解锁): 解绑即失效; 抽奖徽章/会员专属是个人资产, 解绑保留, 注销全失效
const coupleAchievementIds = {
  'checkin7','checkin30','checkin100','checkin365','chat','watch',
  'guardian','album','todo','diary','wish','days100',
};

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
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        AimelyPalette.apply(accent: Store.I.themeAccent, bg: Store.I.appBg,
            official: Store.I.themeName == '奶油粉');
        return MaterialApp(
      title: 'Aimely',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: Store.I.appBg,
        fontFamily: 'ZCOOLKuaiLe',
        fontFamilyFallback: const ['NotoSansSC'],
        colorScheme: ColorScheme.fromSeed(seedColor: Store.I.themeAccent, surface: Store.I.appBg),
        textTheme: TextTheme(
          displaySmall: TextStyle(color: ink, fontSize: 32, height: 1.15, fontWeight: FontWeight.w900),
          headlineSmall: TextStyle(color: ink, fontSize: 24, height: 1.2, fontWeight: FontWeight.w900),
          titleLarge: TextStyle(color: ink, fontSize: 20, height: 1.25, fontWeight: FontWeight.w900),
          titleMedium: TextStyle(color: ink, fontSize: 16, height: 1.3, fontWeight: FontWeight.w800),
          bodyLarge: TextStyle(color: ink, fontSize: 16, height: 1.45),
          bodyMedium: TextStyle(color: ink, fontSize: 15, height: 1.45),
          bodySmall: TextStyle(color: subInk, fontSize: 12.5, height: 1.4),
          labelLarge: TextStyle(color: ink, fontSize: 14, height: 1.25, fontWeight: FontWeight.w800),
          labelMedium: TextStyle(color: subInk, fontSize: 12, height: 1.3, fontWeight: FontWeight.w700),
        ),
        sliderTheme: SliderThemeData(
          activeTrackColor: Store.I.themeAccent, thumbColor: Colors.white,
          inactiveTrackColor: cutePinkSoft, trackHeight: 9),
        dialogTheme: DialogThemeData(
          backgroundColor: Store.I.appBg,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          titleTextStyle: TextStyle(color: ink, fontSize: 19, height: 1.3, fontWeight: FontWeight.w900, fontFamily: 'ZCOOLKuaiLe'),
          contentTextStyle: TextStyle(color: subInk, fontSize: 14.5, height: 1.6, fontFamily: 'ZCOOLKuaiLe'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32), side: const BorderSide(color: Colors.white, width: 2))),
        bottomSheetTheme: BottomSheetThemeData(backgroundColor: Store.I.appBg, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32)))),
        progressIndicatorTheme: ProgressIndicatorThemeData(color: Store.I.themeAccent),
        chipTheme: ChipThemeData(selectedColor: cutePinkSoft, checkmarkColor: Store.I.themeAccent),
        checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith((st) =>
              st.contains(WidgetState.selected) ? Store.I.themeAccent : Colors.white),
          checkColor: const WidgetStatePropertyAll(Colors.white),
          side: BorderSide(color: cutePinkSoft, width: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          materialTapTargetSize: MaterialTapTargetSize.padded,
        ),
        textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(
          foregroundColor: AimelyPalette.deep,
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontWeight: FontWeight.w800, height: 1.3),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        )),
        iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: ink,
        )),
        switchTheme: SwitchThemeData(
          thumbColor: const WidgetStatePropertyAll(Colors.white),
          trackColor: WidgetStateProperty.resolveWith((st) =>
              st.contains(WidgetState.selected) ? Store.I.themeAccent : cutePinkSoft),
          trackOutlineColor: const WidgetStatePropertyAll(Colors.white),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: ink, behavior: SnackBarBehavior.floating,
          insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
          contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
      ),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        // 站酷快乐体字形偏大: 全局行高放宽 + 系统字号缩放封顶, 防数字/按钮文字出框截断
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: mq.textScaler.clamp(
                minScaleFactor: 0.9, maxScaleFactor: 1.15),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              fontFamily: 'ZCOOLKuaiLe',
              fontFamilyFallback: const ['NotoSansSC'],
              color: ink,
              height: 1.3,
            ),
            child: child!,
          ),
        );
      },
      navigatorKey: navKey,
      scrollBehavior: const _AimelyScrollBehavior(),
      home: const Shell(),
        );
      },
    );
  }
}

/// 全局滚动手感: iOS 式回弹, 列表到头有弹性而不是硬停
class _AimelyScrollBehavior extends MaterialScrollBehavior {
  const _AimelyScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

/// 全局状态（本地持久化；双人同步需接后端，见「我的」页说明）
class Store extends ChangeNotifier with WidgetsBindingObserver {
  bool keepAliveOn = false; // 前台服务保活开关(授权中心)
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
  String myBirthday = ''; // 我的生日 yyyy-MM-dd
  String partnerBirthday = ''; // 对方生日(心跳同步, 生日提醒用)
  String myCity = '';
  String mySignature = '';
  int? get myAge {
    final b = DateTime.tryParse(myBirthday);
    if (b == null) return null;
    final now = DateTime.now();
    var age = now.year - b.year;
    if (now.month < b.month || (now.month == b.month && now.day < b.day)) age--;
    return age < 0 ? null : age;
  }
  String myMood = ''; String myMoodDay = ''; String partnerMood = '';
  String dailyLine = ''; String dailyLineDay = '';
  String meetDay = ''; String partnerDailyLine = '';
  String partnerMoodDay = ''; String partnerLineDay = '';
  String inviteCode = ''; bool inviteRedeemed = false;
  String quizMyQ=''; String quizMyA=''; String quizTaQ=''; String quizTaA='';
  String truthMyQ=''; String truthTaQ=''; String truthTaA=''; String truthMyA='';
  List<Map<String,dynamic>> announcements = [];
  List<Map<String,dynamic>> officialTasks = [];
  static String genderLabel(String g) =>
      {'male': '男生', 'female': '女生', 'secret': '不透露'}[g] ?? '不透露';
  String get myGenderLabel => genderLabel(myGender);
  String get partnerGenderLabel =>
      partnerGender.isEmpty ? '未同步' : genderLabel(partnerGender);
  DateTime? startDay;
  bool loaded = false;
  String get displayMe => me.isEmpty ? '我' : me;
  // 未绑定时绝不显示旧数据里的对方名字/称呼, 绑定确认后才显示
  String get displayTa => !bound
      ? '另一半'
      : (taCall.isNotEmpty ? taCall : (ta.isEmpty ? '另一半' : ta));
  bool get showDays => bound && hasStartDay;
  bool get hasStartDay => startDay != null;
  // 配对码: myCode 随机生成发给另一半; coupleCode 是绑定后双方共用的频道码
  String myCode = '';
  int myCodeAt = 0; // 配对码生成时间(ms), 24小时过期
  bool get myCodeExpired =>
      myCodeAt > 0 &&
      DateTime.now().millisecondsSinceEpoch - myCodeAt >
          const Duration(hours: 24).inMilliseconds;
  String get myCodeExpiryLabel {
    if (myCodeAt == 0) return '配对码 24 小时内有效';
    final left = const Duration(hours: 24).inMilliseconds -
        (DateTime.now().millisecondsSinceEpoch - myCodeAt);
    if (left <= 0) return '配对码已过期，点「重新生成」换一个';
    final h = left ~/ 3600000;
    final m = (left % 3600000) ~/ 60000;
    return '配对码还剩 $h 小时 $m 分钟有效';
  }
  String coupleCode = '';
  // 绑定确认: 服务端 pair_codes 为准(对方输入码绑定成功即已绑定),
  // checkBindingStatus 每分钟/登录/进绑定页时查服务端同步; MQTT 消息只是加速确认。
  // 旧版只等 MQTT 消息, 对方绑完关 App/消息丢失就永远卡在等待确认。
  bool partnerConfirmed = false;
  bool get bound => coupleCode.isNotEmpty && partnerConfirmed;
  bool get pendingBind => coupleCode.isNotEmpty && !partnerConfirmed;
  String get syncCode => coupleCode.isNotEmpty ? coupleCode : myCode;
  String partnerPhone = '';
  // 邮箱账号 (Supabase Auth); 情侣码/身份/称呼存账号 metadata 跟账号走
  String accountEmail = '';
  String accountUserId = ''; // 账号切换判定按 user_id, 同账号换邮箱不算切换
  bool get loggedIn => accountEmail.isNotEmpty;
  // QQ 首登自动建号的合成邮箱, 收不到邮件, 账号页给绑定真邮箱入口
  bool get isQqSyntheticEmail =>
      accountEmail.toLowerCase().endsWith('@qq.aimely.local');
  // QQ 绑定状态: null=还没查到, true=已绑, false=未绑 (服务端 qq-login status)
  bool? qqBound;
  // 本次登录后同意状态是否已与服务端同步过: 没同步前不弹权限请求,
  // 避免本地开关被退出清空、服务端其实已同意时误弹「请求开启」
  bool _consentServerSynced = false;
  // 已处理提醒的账号维度持久化 (已拒绝权限/已看成就/已处理消息):
  // 退出登录清本机资料时保留 uiSeen_<userId>, 同账号重登不重复弹
  String _uiSeenAccountId = '';
  bool _achievementSeedPending = false;
  bool _uiSeenLoaded = false;

  Future<void> _persistUiSeen() async {
    final uid = _sb?.auth.currentUser?.id ?? _uiSeenAccountId;
    if (uid.isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('uiSeen_$uid', jsonEncode({
        'declined': declinedConsent.toList(),
        'seenAchievements': seenAchievements.toList(),
        'achievementsSeeded': _achievementsSeeded,
        'seenMids': seenMids.toList().reversed.take(300).toList().reversed.toList(),
      }));
    } catch (_) {}
  }

  Future<void> _loadUiSeenFor(String uid) async {
    if (uid.isEmpty) return;
    if (uid == _uiSeenAccountId) {
      _uiSeenLoaded = true;
      _maybeShowPendingConsentRequests();
      return;
    }
    _uiSeenAccountId = uid;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('uiSeen_$uid');
      if (raw != null) {
        final m = jsonDecode(raw) as Map;
        declinedConsent
          ..clear()
          ..addAll((m['declined'] as List? ?? []).map((e) => '$e'));
        seenAchievements
          ..clear()
          ..addAll((m['seenAchievements'] as List? ?? []).map((e) => '$e'));
        seenMids
          ..clear()
          ..addAll((m['seenMids'] as List? ?? []).map((e) => '$e'));
        _achievementsSeeded = m['achievementsSeeded'] == true;
        _achievementSeedPending = !_achievementsSeeded;
      } else {
        // 本机第一次见这个账号: 已解锁成就等服务端资产同步后静默种子,
        // 不把历史成就当新解锁连环弹
        declinedConsent.clear();
        seenAchievements.clear();
        _achievementsSeeded = false;
        _achievementSeedPending = true;
      }
    } catch (_) {}
    _uiSeenLoaded = true;
    _maybeShowPendingConsentRequests();
  }

  /// 查当前账号 QQ 绑定状态 (只回是否绑定, openid 不下发)
  Future<void> refreshQqBound() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    try {
      final res = await sb.functions.invoke('qq-login', body: {'mode': 'status'});
      final data = res.data;
      if (data is Map && data['ok'] == true && data['bound'] is bool) {
        if (qqBound != data['bound']) {
          qqBound = data['bound'] as bool;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  void markQqBound() {
    qqBound = true;
    notifyListeners();
  }

  /// QQ 合成邮箱账号绑定真邮箱成功后调用: 刷新会话拿到新邮箱
  /// (服务端已改 auth.users.email, 本地 session 里的还是旧的),
  /// 再触发欢迎邮件——首登时它发去了合成邮箱, 这次能真收到。
  Future<void> onEmailBound(String email) async {
    final sb = _sb;
    if (sb == null) return;
    // 相册本地隔离键含邮箱, 换邮箱后 scope 变了; 先快照内存相册,
    // 刷新会话后恢复并写到新 scope 下, 不然本地相册会看起来被清空。
    final albumSnapshot = List.of(album);
    final deletedSnapshot = Set.of(deletedPhotoIds);
    try {
      await sb.auth.refreshSession();
    } catch (_) {}
    final u = sb.auth.currentUser;
    accountEmail = u?.email ?? email;
    if (u != null) accountUserId = u.id;
    if (albumSnapshot.isNotEmpty && album.isEmpty) {
      album
        ..clear()
        ..addAll(albumSnapshot);
      deletedPhotoIds
        ..clear()
        ..addAll(deletedSnapshot);
    }
    await _saveAlbum();
    notifyListeners();
    if (u != null && !isQqSyntheticEmail) {
      _welcomeEmailSentFor = '';
      _maybeSendWelcomeEmail(u);
    }
  }
  // 账号封禁 (后台封禁后服务端拒绝, App 显示封禁页+申诉; 本地缓存防离线绕过)
  bool accountBanned = false;
  bool deletionPending = false; // 注销冷静期中
  String deletionDeleteAfter = '';
  bool _deletionPromptShown = false;
  String banReason = '';
  String bannedAt = '';
  String appealStatus = ''; // ''/pending/approved/rejected
  String appealReviewNote = '';
  String _banEmailFlushedFor = ''; // 封禁邮件兜底触发标记(按封禁时间): 每次封禁只触发一次
  Timer? _accountSyncTimer;
  Timer? _statusTimer;
  bool _welcomeEmailChecking = false;
  String _welcomeEmailSentFor = ''; // 本地标记(按邮箱): 欢迎邮件只触发一次
  // 对方同步过来的真实状态 (绑定+对方开着 App 时更新)
  String partnerWifi = '';
  String partnerNetwork = ''; // wifi/mobile/ethernet/none, ''=还没同步到
  int? partnerBattery;
  bool partnerCharging = false;
  double? partnerLat, partnerLng, myLat, myLng;
  String myWifi = '';
  String myNetwork = ''; // wifi/mobile/ethernet/none, 不持久化冒充实时
  // 步数(本机传感器真读) / 天气(Open-Meteo 按位置真查) / 轨迹(定位点真记录)
  int? mySteps;
  int? partnerSteps;
  String myWeather = '';
  String partnerWeather = '';
  // ---- 全跑通功能状态 ----
  Map<String, dynamic> myDeviceState = {};
  Map<String, dynamic> partnerDeviceState = {};
  Map<String, dynamic> partnerUsage = {};
  List<Map<String, dynamic>> partnerCalls = [];
  final List<Map<String, dynamic>> geofences = [];
  final Set<String> deletedGeofenceIds = {};
  final Map<String, bool> _geofenceInside = {};
  int partnerTypingAt = 0;
  int partnerReadAt = 0; // 对方读到我消息的时刻
  int partnerReadUpToTs = 0; // 对方已读到我哪条消息(消息 ts), 实时已读判定
  int _lastReadSentUpTo = 0;
  String partnerCoupleTitle = '';
  String partnerScreenB64 = '';
  bool myLocationAlways = false; // 本机后台定位(始终允许)是否已授
  bool partnerLocationAlways = false;
  String lastCommandStatus = ''; // 远程守护最近指令状态(等待回执/已回执/超时)
  final Map<String, Timer> _pendingCommands = {};
  int _offlineNotifiedFor = 0;
  int _lastUsageSyncAt = 0;
  int _lastTypingSentAt = 0;
  int _stepBaseline = -1;
  String _stepBaselineDay = '';
  StreamSubscription<StepCount>? _stepSub;
  final List<Map<String, dynamic>> myTrack = [];
  final List<Map<String, dynamic>> partnerTrack = [];
  bool partnerOnline = false;
  int partnerStatusAt = 0; // 对方状态(电量/步数/WiFi/天气/位置)真实采集上报时间
  /// 数据新鲜度标注: 不拿旧值冒充实时, 过期明说等待同步
  String get partnerStatusFreshLabel {
    if (!bound) return '绑定后显示';
    if (partnerStatusAt <= 0) return '等待对方同步真实状态…';
    final t = DateTime.fromMillisecondsSinceEpoch(partnerStatusAt);
    final hh = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final ageSec =
        (DateTime.now().millisecondsSinceEpoch - partnerStatusAt) ~/ 1000;
    if (ageSec < 90) return '状态实时更新于 $hh';
    if (ageSec < 180) return '状态更新于 $hh';
    return '状态更新于 $hh · 已${ageSec ~/ 60}分钟未更新，等待对方同步';
  }
  bool syncConnected = false;
  int lastPartnerAt = 0; // 最近收到对方消息时间, 超90秒判离线
  bool rtConnected = false; // Supabase 备用通道是否连通
  RealtimeChannel? _rtChannel;
  String _rtCode = '';
  int _rtLastTryMs = 0;
  // 数据库同步通道游标: 已拉到的最大消息 id, 持久化防重复/防漏
  int _syncCursor = 0;
  bool _syncCursorInit = false;
  bool _syncRewindDone = false; // v1.5.27 一次性回退游标补收漏掉的聊天
  int _lastOpenReportAt = 0; // 打开 App 报备节流, 防反复开关刷屏
  int _lastScreenReportAt = 0; // 亮/熄/解锁报备节流: 5分钟内只报一条, 防刷屏
  int _lastCallReportAt = 0; // 通话记录只报最新一条一次
  int _lastAppOpenCheckAt = 0; // 打开App报备检查节流(1分钟查一次使用统计)
  int _lastAppOpenStart = 0; // 已报备的最新应用会话开始时刻, 防重复报同一打开
  String _lastWifiReport = ''; // WiFi名读不到时不重复报同一网络
  bool _syncPolling = false;
  Timer? _syncPollTimer;
  bool dbSyncOk = false; // 数据库通道最近一次拉取是否成功
  String get syncStatusLabel {
    final mqtt = SyncService.I.brokerCount;
    final parts = <String>[
      if (dbSyncOk) '同步通道已连接',
      if (mqtt > 0) '实时通道已连接($mqtt/2)',
      if (rtConnected) '备用通道已连接',
    ];
    if (lastPartnerAt > 0) {
      final sec =
          (DateTime.now().millisecondsSinceEpoch - lastPartnerAt) ~/ 1000;
      parts.add(sec < 90 ? '对方${sec}秒前有消息' : '对方${sec ~/ 60}分钟没消息');
    }
    return parts.isEmpty ? '同步通道连接中…' : parts.join(' · ');
  }
  final List<ChatItem> timeline = [];
  String _lastCoupleCode = ''; // 上一段绑定的情侣码: 换对象绑定时清旧空间数据防泄漏

  /// 对方网络一句话: WiFi 显示名字, 不是 WiFi 只说移动网络在线, 不分几G
  String get partnerNetworkLabel {
    if (!bound) return '绑定后显示';
    switch (partnerNetwork) {
      case 'wifi':
        return partnerWifi.isNotEmpty ? 'WiFi「$partnerWifi」' : 'WiFi在线';
      case 'mobile':
        return '移动网络在线';
      case 'ethernet':
        return '有线网络在线';
      case 'none':
        return '无网络';
      default:
        // 旧版对方只发 wifi 名: 有名字才显示, 没有不拿旧值冒充
        return partnerWifi.isNotEmpty ? 'WiFi「$partnerWifi」' : '等待对方同步';
    }
  }
  /// 首页网络格主行/副行, 排版: 主行状态, 副行 WiFi 名或对方网络
  String get partnerNetworkValue {
    if (!bound) return '--';
    switch (partnerNetwork) {
      case 'wifi': return 'WiFi在线';
      case 'mobile': return '移动网络在线';
      case 'ethernet': return '有线在线';
      case 'none': return '无网络';
      default: return partnerWifi.isNotEmpty ? 'WiFi在线' : '--';
    }
  }
  String get partnerNetworkSub {
    if (!bound) return '绑定后显示';
    if (partnerNetwork == 'wifi' || (partnerNetwork.isEmpty && partnerWifi.isNotEmpty)) {
      return partnerWifi.isNotEmpty ? partnerWifi : '对方网络';
    }
    return partnerNetwork.isEmpty ? '等待对方同步' : '对方网络';
  }
  double? get distanceKm {
    if (myLat == null || partnerLat == null) return null;
    return Geolocator.distanceBetween(myLat!, myLng!, partnerLat!, partnerLng!) / 1000;
  }
  final Map<String, bool> toggles = {
    '定位共享': false,
    '自动报备': false,
    '手机状态': false,
    'App使用统计': false,
    '通话记录': false,
    '远程锁屏': false,
    '实时截屏': false,
    '录音播报': false,
    '纪念日每天提醒': false,
    '纪念日前7天提醒': false,
    '纪念日前3天提醒': false,
    '纪念日前1天提醒': false,
    '开屏显示天数': false,
  };
  // 权限同意: 我的开关=我已同意, partnerConsent=对方同意状态,
  // 双方都同意才生效, 任一方关掉立即失效。
  static const consentKeys = [
    '定位共享', '自动报备', '手机状态', 'App使用统计',
    '通话记录', '远程锁屏', '实时截屏', '录音播报',
  ];
  static const consentDesc = {
    '定位共享': '位置、距离、轨迹与定位提醒',
    '自动报备': '打开 App、WiFi、电量、步数、天气',
    '手机状态': '打开/关闭手机、使用时长、休眠与夜深提醒',
    'App使用统计': '当日用过的 App、次数、时长、活动时间线与打开了什么 App 的报备',
    '通话记录': '去电/来电记录（有备注显示备注名+尾号，无备注显示全部号码；双方同意+Plus才同步）',
    '远程锁屏': '对方可一键锁定你的手机屏幕',
    '实时截屏': '对方发起后需你在手机上确认，才会截取当前屏幕',
    '录音播报': '对方按住录的语音在你手机上自动播放',
  };
  final Map<String, bool> partnerConsent = {
    for (final k in consentKeys) k: false,
  };
  // 敏感功能 Aimely Plus 专属: 双方同意之外还要会员生效, 服务端同样校验;
  // 基础定位/自动报备/手机状态免费, 不挡新用户。
  static const memberConsentKeys = {
    'App使用统计', '通话记录', '远程锁屏', '实时截屏', '录音播报',
  };
  bool consentNeedsMember(String k) => memberConsentKeys.contains(k);
  int unreadChat = 0; // 未读聊天数, 消息 tab 红点
  int shellTab = 0; // 当前底部 tab, 消息页时新消息不算未读
  final Set<String> seenMids = {}; // 已处理可靠消息 id, 防双通道/保留重投重复
  final Set<String> timelineKeys = {}; // 游戏/心情进消息的去重键(事件+心跳补齐只一条)

  /// 游戏/心情/真心话进消息时间线: 同一内容只加一次。
  /// 旧版心跳状态先把变化吃掉, 事件再到时判无变化不加时间线,
  /// 对方消息页什么都看不到, 也不知道同步没同步。
  bool addTimelineOnce(String key, String text, {bool mine = false, int ts = 0}) {
    // 以时间线本身为准去重: 去重键单独落盘, save 中途被杀/并发覆盖时
    // 键丢了但消息在, 三通道(checkin/checkin_state/心跳/服务端拉取)
    // 会各加一条同文案。消息带 mid=key 后同 JSON 落盘, 不再对不上。
    if (timeline.any((e) => e.mid == key)) {
      timelineKeys.add(key);
      return false;
    }
    if (!timelineKeys.add(key)) return false;
    if (timelineKeys.length > 400) timelineKeys.remove(timelineKeys.first);
    final at = ts > 0 ? ts : DateTime.now().millisecondsSinceEpoch;
    timeline.add(ChatItem(text,
        mine: mine,
        time: _hhmm(DateTime.fromMillisecondsSinceEpoch(at)),
        isReport: true, mid: key, ts: at));
    if (!mine && shellTab != 1) unreadChat++;
    save();
    return true;
  }
  /// 对方签到补通知: 一次性 checkin 消息丢了, 靠心跳/服务端兜底
  /// 发现新签到日期时也要进消息并通知, 只补今天和昨天, 不刷旧账。
  void _notePartnerCheckins(Set<String> before, [String who = '']) {
    final name = who.isEmpty ? displayTa : who;
    final yesterday =
        dayKey(DateTime.now().subtract(const Duration(days: 1)));
    for (final d in partnerCheckins.difference(before)) {
      if (d != todayKey && d != yesterday) continue;
      final text = d == todayKey ? '$name 已签到打卡' : '$name 补签了昨天';
      if (addTimelineOnce('rcheckin|$d', text)) {
        _notifyIfBackground(text);
      }
    }
  }

  /// 提醒进消息时间线: 真实数据判定, 每类每天最多一条, 不刷屏。
  /// mid='remind:<类>:<日期>' 标识, 条件消失时更新/移除同一条。
  void refreshReminders() {
    if (!bound || !loaded) return;
    final now = DateTime.now();
    final today = _dateOnly(now);
    final desired = <String, String>{};
    String when(int d) => d == 0 ? '就是今天' : '还有 $d 天';
    // 对方今天没签到: 9点后提醒一次; 签到后把同一条更新成已签到
    if (!partnerCheckedToday && now.hour >= 9) {
      desired['remind:partner-checkin:$todayKey'] =
          '$displayTa 今天还没签到，提醒 Ta 一起来打卡吧';
    } else if (partnerCheckedToday &&
        timeline.any((e) => e.mid == 'remind:partner-checkin:$todayKey' &&
            e.text.contains('还没签到'))) {
      desired['remind:partner-checkin:$todayKey'] =
          '$displayTa 今天已签到啦';
    }
    // 我今天没签到: 20点后提醒自己, 签完自动消失
    if (!checkedToday && now.hour >= 20) {
      desired['remind:my-checkin:$todayKey'] =
          '你今天还没签到，别断了连续打卡哦';
    }
    // 纪念日/整百天临近: 7/3/1/0 天各提醒一次
    final ann = toAnniversary;
    if (ann != null && [7, 3, 1, 0].contains(ann)) {
      desired['remind:anniversary:$todayKey'] =
          '在一起周年纪念日${when(ann)}，提前准备小惊喜吧';
    } else if (showDays && [7, 3, 1, 0].contains(to100)) {
      desired['remind:hundred:$todayKey'] =
          '在一起 $nextHundredDay 天纪念日${when(to100)}';
    }
    // 见面倒计时临近
    final meet = DateTime.tryParse(meetDay);
    if (meet != null) {
      final d = _dateOnly(meet).difference(today).inDays;
      if ([7, 3, 1, 0].contains(d)) {
        desired['remind:meet:$todayKey'] = '见面日${when(d)}，期待见面';
      }
    }
    // 对方生日临近
    final pb = DateTime.tryParse(partnerBirthday);
    if (pb != null) {
      var next = DateTime(today.year, pb.month, pb.day);
      if (next.isBefore(today)) next = DateTime(today.year + 1, pb.month, pb.day);
      final d = next.difference(today).inDays;
      if ([7, 3, 1, 0].contains(d)) {
        desired['remind:partner-birthday:$todayKey'] =
            '$displayTa 的生日${when(d)}，别忘了准备祝福';
      }
    }
    // 会员快到期/刚过期: 7/3/1 天与过期3天内各提醒
    if (isMember && memberDaysLeft != null &&
        [7, 3, 1].contains(memberDaysLeft)) {
      desired['remind:member:$todayKey'] =
          'Aimely Plus 还有 $memberDaysLeft 天到期，一人续费两个人一起生效';
    } else if (memberExpired && memberUntil != null &&
        today.difference(_dateOnly(memberUntil!)).inDays <= 3) {
      desired['remind:member:$todayKey'] =
          'Aimely Plus 已到期，续费后两个人一起恢复会员权益';
    }
    // 365打卡里程碑临近: 还差3/2/1天
    if (coupleStreak > 0) {
      final left = nextMilestoneDay - streakInCycle;
      if (left >= 1 && left <= 3) {
        desired['remind:milestone:$todayKey'] =
            '连续双人打卡 $coupleStreak 天，再坚持 $left 天就到 $nextMilestoneDay 天里程碑啦';
      }
    }
    // 愿望/100件小事进度: 每周一提醒一次未完成, 不天天刷
    if (now.weekday == DateTime.monday) {
      final undoneWishes = wishes.where((w) => w['done'] != true).length;
      if (undoneWishes > 0) {
        desired['remind:wish:$todayKey'] =
            '愿望清单还有 $undoneWishes 个没实现，这周挑一个一起完成吧';
      }
      if (checked.isNotEmpty && checked.length < 100) {
        desired['remind:hundred-things:$todayKey'] =
            '100件小事已完成 ${checked.length}/100，这周再一起做一件吧';
      }
    }
    var changed = false;
    // 条件消失的今日提醒移除(历史日期的保留为记录)
    timeline.removeWhere((e) {
      if (!e.mid.startsWith('remind:')) return false;
      if (!e.mid.endsWith(':$todayKey')) return false;
      if (desired.containsKey(e.mid)) return false;
      changed = true;
      return true;
    });
    desired.forEach((key, text) {
      final i = timeline.indexWhere((e) => e.mid == key);
      if (i < 0) {
        timeline.add(ChatItem(text,
            mine: false, time: _hhmm(now), isReport: true, mid: key,
            ts: now.millisecondsSinceEpoch));
        if (shellTab != 1) unreadChat++;
        changed = true;
      } else if (timeline[i].text != text) {
        timeline[i] = ChatItem(text,
            mine: false, time: timeline[i].time, isReport: true, mid: key);
        changed = true;
      }
    });
    if (changed) {
      notifyListeners();
      save();
    }
  }
  final Set<String> declinedConsent = {}; // 已拒绝的权限, 对方重开前不反复弹窗
  bool _consentLocalSet = false; // 本机设过同意开关(区分重装后从服务端恢复)
  final Set<String> _consentDialogOpen = {};
  bool _seenMid(String mid) {
    if (mid.isEmpty) return false;
    if (seenMids.contains(mid)) return true;
    seenMids.add(mid);
    if (seenMids.length > 300) seenMids.remove(seenMids.first);
    return false;
  }
  bool consentEffective(String k) =>
      bound && (toggles[k] ?? false) && (partnerConsent[k] ?? false) &&
      (!consentNeedsMember(k) || isMember);
  String consentLabel(String k) {
    if (!bound) return pendingBind ? '等待绑定确认后生效' : '未绑定，绑定后双方同意才生效';
    final mine = toggles[k] ?? false;
    final theirs = partnerConsent[k] ?? false;
    if (mine && theirs && consentNeedsMember(k) && !isMember) {
      return '双方已同意 · Aimely Plus 生效后可用';
    }
    if (mine && theirs) return '双方已同意 · 已生效';
    if (mine) return '我已同意 · 等对方同意';
    if (theirs) return '对方已同意 · 等我同意';
    return '未开启，双方同意才生效';
  }

  /// 开/关我的同意: 开启时发请求给对方弹窗确认, 关闭立即失效并同步
  void setConsent(String k, bool v) {
    if (v && consentNeedsMember(k) && !isMember) {
      final ctx = navKey.currentContext;
      if (ctx != null) {
        toast(ctx, '「$k」是 Aimely Plus 专属，开通后两个人一起生效');
        push(ctx, const MemberPage());
      }
      return;
    }
    _consentLocalSet = true;
    toggles[k] = v;
    syncConsentServer(push: true);
    notifyListeners();
    save();
    publishConsentState();
    if (v) declinedConsent.remove(k);
    if (v && bound && !(partnerConsent[k] ?? false)) {
      // 可靠投递: 对方离线时保留消息补投, 上线即弹同意/拒绝
      SyncService.I.publishReliable({'type': 'consent_request', 'key': k});
    }
    if (v) {
      // 敏感功能开开关顺带申请系统授权, 没授权同步不到真实数据
      () async {
        try {
          if (k == 'App使用统计') await DeviceBridge.openUsageAccess();
          if (k == '通话记录') await DeviceBridge.requestCallLog();
          if (k == '远程锁屏') await DeviceBridge.requestDeviceAdmin();
          if (k == '实时截屏') await DeviceBridge.requestScreenCapture();
        } catch (_) {}
        refreshMyStatus();
      }();
    }
    if (k == '定位共享' || k == '自动报备') {
      if (v) {
        // 开双人开关顺带申请系统权限: 旧版只开开关不申请定位权限,
        // 位置/WiFi 采不到, 对方永远看不到 (电量不受影响但也被同意门控)
        () async {
          await requestBackgroundLocation();
          if (k == '自动报备') {
            try {
              await Permission.activityRecognition.request();
            } catch (_) {}
            _startPedometer();
          }
          await refreshMyStatus();
          SyncService.I.publishStatus();
        }();
      } else {
        refreshMyStatus();
        SyncService.I.publishStatus();
      }
    }
  }

  /// 后台定位: 先前台再始终允许(Android 11+ 必须分两步),
  /// 没授始终允许锁屏揣兜里围栏判定拿不到新位置。
  Future<bool> requestBackgroundLocation() async {
    try {
      var st = await Permission.locationWhenInUse.request();
      if (!st.isGranted) { myLocationAlways = false; return false; }
      st = await Permission.locationAlways.request();
      myLocationAlways = st.isGranted;
      if (!st.isGranted) {
        final ctx = navKey.currentContext;
        if (ctx != null) {
          toast(ctx, '到达/离开提醒需要定位选「始终允许」，请在系统设置里改');
        }
      }
      notifyListeners();
      return myLocationAlways;
    } catch (_) { return false; }
  }

  void publishConsentState() {
    if (coupleCode.isEmpty) return;
    // 同意状态必须送达: 丢了对方就一直等同意, 步数/电量/WiFi/天气全不显示
    SyncService.I.publishReliable({
      'type': 'consent_state',
      'consent': {
        for (final k in consentKeys) k: toggles[k] ?? false,
        // 旧版对方只认「语音播报」, 镜像一份免得它一直等同意
        '语音播报': toggles['录音播报'] ?? false,
      },
    });
  }

  /// 同意状态服务端同步: 我的开关存服务器, 对方的从服务器拉。
  /// 打开 App/切回前台/每分钟都同步, 不再只靠 MQTT 消息
  /// (消息丢了两边都卡在「等对方同意」, 步数电量等全不显示)。
  Future<void> syncConsentServer({bool push = false}) async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    try {
      final data = (push || _consentLocalSet)
          ? await sb.rpc('set_my_consent', params: {
              'p_consent': {
                for (final k in consentKeys) k: toggles[k] ?? false,
                // 服务端旧白名单只认「语音播报」会丢弃「录音播报」,
                // 两键同值一起传, 新旧服务端都存得下
                '语音播报': toggles['录音播报'] ?? false,
              }
            })
          : await sb.rpc('get_couple_consent');
      if (data is! Map) return;
      _consentServerSynced = true;
      // 重装/新手机本机没设过: 恢复服务器上我的同意
      if (!_consentLocalSet && data['mine'] is Map) {
        var changed = false;
        final mineMap = Map<dynamic, dynamic>.from(data['mine'] as Map);
        mineMap['录音播报'] ??= mineMap['语音播报'];
        for (final k in consentKeys) {
          final v = mineMap[k];
          if (v is bool && (toggles[k] ?? false) != v) {
            toggles[k] = v;
            changed = true;
          }
        }
        if (changed) {
          _consentLocalSet = true;
          notifyListeners();
          save();
        }
      }
      final before = consentKeys
          .map((k) => partnerConsent[k] ?? false)
          .toList();
      _onConsentMap(data['partner']);
      final after = consentKeys
          .map((k) => partnerConsent[k] ?? false)
          .toList();
      if (before.toString() != after.toString()) {
        // 对方同意状态变了: 立刻采集并推一份状态, 对方马上能看到
        refreshMyStatus();
        SyncService.I.publishStatus();
        notifyListeners();
      }
      // 服务端状态齐了再处理待弹的权限请求 (真待同意才弹)
      _maybeShowPendingConsentRequests();
    } catch (_) {
      // SQL 未部署/网络失败静默, MQTT 同意通道仍兜底
    }
  }

  void _onConsentMap(Object? raw) {
    if (raw is Map) {
      // 旧版对方发的「语音播报」同意按「录音播报」认
      final map = Map<dynamic, dynamic>.from(raw);
      map['录音播报'] ??= map['语音播报'];
      for (final k in consentKeys) {
        if (map[k] is bool) {
          final was = partnerConsent[k] ?? false;
          partnerConsent[k] = map[k] as bool;
          if (!was && (partnerConsent[k] ?? false)) {
            declinedConsent.remove(k); // 对方重新开启, 可以再问一次
          }
        }
      }
      save();
      _maybeShowPendingConsentRequests();
    }
  }

  /// 对方已同意、我还没同意、我也没拒绝过 -> 弹同意/拒绝。
  /// 必须等本次登录后与服务端同步过同意状态再弹: 退出登录会清本地
  /// 开关, 服务端其实已同意时抢先弹就是误报 (东东真机反馈)。
  /// 新请求在同步完成后仍会弹; 任一方关闭立即失效逻辑不变。
  void _maybeShowPendingConsentRequests() {
    if (!bound || !_consentServerSynced || !_uiSeenLoaded) return;
    for (final k in consentKeys) {
      if ((partnerConsent[k] ?? false) &&
          !(toggles[k] ?? false) &&
          !declinedConsent.contains(k)) {
        _showConsentRequest(displayTa, k);
      }
    }
  }

  final Set<String> checked = {};
  // ---- Aimely Plus / 365双人打卡 / 积分 ----
  int points = 0;
  int makeupCards = 0;
  int lotteryTickets = 0; // 30积分兑换/任务发放的抽奖次数, 抽奖时优先使用
  int lotteryDrawsToday = 0;
  int lotteryExchangesToday = 0;
  int doubleCards = 0; // 双倍积分卡, 次日签到自动消耗
  String coupleTitle = ''; // 抽奖成就徽章名(服务端库存字段沿用 title)
  int coupleTitleLevel = 0;
  String equippedTitleId = ''; // 旧佩戴字段保留兼容, 成就系统不再佩戴
  static const coupleTitles = ['心动收藏家','甜蜜搭档','心有灵犀','形影不离','天生一对','白头偕老'];
  final Set<String> seenAchievements = {};
  bool _achievementsSeeded = false;
  bool _achievementDialogShowing = false;
  bool _achievementCheckQueued = false;
  // 成就进度: (当前, 目标, 单位), 全部按真实数据算, 不造假
  (int,int,String) achievementProgress(CoupleTitleDef t) => switch (t.id) {
    'checkin7' => (coupleStreak, 7, '天'),
    'checkin30' => (coupleStreak, 30, '天'),
    'checkin100' => (coupleStreak, 100, '天'),
    'checkin365' => (coupleStreak, 365, '天'),
    'chat' => (timeline.where((e) => !e.isReport).length, 100, '条'),
    'watch' => (claimedTasks.any((e) => e.startsWith('weekend-watch-')) ? 1 : 0, 1, '次'),
    'guardian' => (consentEffective('定位共享') ? 1 : 0, 1, '项'),
    'album' => (album.length, 20, '张'),
    'todo' => (todoDone.length, 20, '件'),
    'diary' => (diary.length, 10, '篇'),
    'wish' => (wishes.length, 10, '个'),
    'days100' => (days, 100, '天'),
    'luck1' => (coupleTitleLevel, 1, '级'),
    'luck2' => (coupleTitleLevel, 3, '级'),
    'luck3' => (coupleTitleLevel, 5, '级'),
    'luck4' => (coupleTitleLevel, 6, '级'),
    'plus1' => (isMember ? 1 : 0, 1, '项'),
    'plus2' => (isMember && memberPlan == 'year' ? 1 : 0, 1, '项'),
    'plus3' => (isMember && memberPlan == 'quarter' ? 1 : 0, 1, '项'),
    'plus4' => (isMember && memberPlan == 'month' ? 1 : 0, 1, '项'),
    _ => (0, 1, '项'),
  };
  bool titleUnlocked(CoupleTitleDef t) {
    final pr = achievementProgress(t);
    return pr.$1 >= pr.$2;
  }
  bool achievementUnlocked(CoupleTitleDef t) => titleUnlocked(t);
  int get unlockedAchievementCount =>
      coupleTitleCatalog.where(titleUnlocked).length;
  String get coupleTitleLabel => coupleTitle.isEmpty
      ? '' : '$coupleTitle Lv.$coupleTitleLevel';
  // 新解锁成就弹窗: 老用户升级时已解锁的先静默标记, 之后新解锁才弹,
  // 一次只弹一个, 关掉再弹下一个, 不刷屏。
  void scheduleAchievementCheck() {
    if (!_achievementsSeeded || _achievementCheckQueued) return;
    _achievementCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _achievementCheckQueued = false;
      _showNextAchievementUnlock();
    });
  }
  Future<void> _showNextAchievementUnlock() async {
    if (_achievementDialogShowing) return;
    final ctx = navKey.currentContext;
    if (ctx == null || !loaded) return;
    CoupleTitleDef? next;
    for (final t in coupleTitleCatalog) {
      if (titleUnlocked(t) && !seenAchievements.contains(t.id)) { next = t; break; }
    }
    if (next == null) return;
    final def = next;
    seenAchievements.add(def.id);
    _achievementDialogShowing = true;
    await save();
    if (!ctx.mounted) { _achievementDialogShowing = false; return; }
    HapticFeedback.heavyImpact();
    await showDialog<void>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28),
            side: const BorderSide(color: Colors.white, width: 2)),
        title: const Text('成就解锁', textAlign: TextAlign.center),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Transform.rotate(angle: -0.04,
              child: StickerIcon(def.icon, size: 84)),
          const SizedBox(height: 10),
          Text(def.name, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: ink)),
          const SizedBox(height: 6),
          Text('${def.category} · ${def.unlock}',
              textAlign: TextAlign.center,
              style: TextStyle(color: subInk, height: 1.5)),
          const SizedBox(height: 8),
          Text('已解锁 $unlockedAchievementCount / ${coupleTitleCatalog.length}',
              style: TextStyle(color: pink, fontWeight: FontWeight.w900)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dctx),
              child: const Text('太棒了')),
          TextButton(
              onPressed: () {
                Navigator.pop(dctx);
                final c = navKey.currentContext;
                if (c != null) push(c, const AchievementsPage());
              },
              child: const Text('看成就图鉴')),
        ],
      ),
    );
    _achievementDialogShowing = false;
    scheduleAchievementCheck();
  }
  DateTime? themeTrialUntil; // 主题体验到期
  DateTime? frameTrialUntil; // 相框体验到期
  bool get themeTrialActive =>
      themeTrialUntil != null && themeTrialUntil!.isAfter(DateTime.now());
  bool get frameTrialActive =>
      frameTrialUntil != null && frameTrialUntil!.isAfter(DateTime.now());
  bool get canUseExclusiveTheme => isMember || themeTrialActive;
  bool get canUseExclusiveFrame => isMember || frameTrialActive;
  int monthCardQuals = 0; // 历史字段, 保留兼容旧数据
  String memberPlan = ''; // ''=普通用户; month/quarter/year
  DateTime? memberUntil;
  bool get isMember =>
      memberPlan.isNotEmpty &&
      memberUntil != null &&
      memberUntil!.isAfter(DateTime.now());
  int? get memberDaysLeft => memberUntil == null
      ? null
      : memberUntil!.difference(DateTime.now()).inDays +
          (memberUntil!.isAfter(DateTime.now()) ? 1 : 0);
  bool get memberExpiringSoon =>
      isMember && memberDaysLeft != null && memberDaysLeft! <= 7;
  bool get memberExpired =>
      memberPlan.isNotEmpty && memberUntil != null && !isMember;
  String get memberLabel => isMember
      ? '${{'month':'Aimely 初心月','quarter':'Aimely 心动季','year':'Aimely 四季'}[memberPlan] ?? 'Aimely Plus'} · 至 ${memberUntil!.year}-${memberUntil!.month}-${memberUntil!.day}'
      : '普通用户';
  final Set<String> myCheckins = {};
  final Set<String> partnerCheckins = {};
  final Set<String> claimedMilestones = {};
  final Set<String> claimedTasks = {};
  final List<Map<String, dynamic>> diary = [];
  final List<Map<String, dynamic>> wishes = [];
  String jarGoalName = '一起去旅行';
  int jarTarget = 5200;
  int jarSaved = 0;
  final Set<String> jarDays = {};
  String themeName = '奶油粉';
  String albumFrame = '无相框';
  static const themeNames = [
    '奶油粉', '蜜桃橙', '柠檬黄', '樱花粉', '玫瑰红', '薰衣草',
    '葡萄紫', '天空蓝', '海盐蓝', '薄荷绿', '抹茶绿', '可可棕',
  ];
  Color get appBg => const {
        '奶油粉': Color(0xFFFFF6F8),
        '蜜桃橙': Color(0xFFFFE8D6),
        '柠檬黄': Color(0xFFFFF3C4),
        '樱花粉': Color(0xFFFFE0EC),
        '玫瑰红': Color(0xFFFFDCE4),
        '薰衣草': Color(0xFFE6DEFF),
        '葡萄紫': Color(0xFFEBDFFF),
        '天空蓝': Color(0xFFDCEEFF),
        '海盐蓝': Color(0xFFD2F2F7),
        '薄荷绿': Color(0xFFDDF5E4),
        '抹茶绿': Color(0xFFE4F0CE),
        '可可棕': Color(0xFFF0DFCE),
      }[themeName] ?? cream;
  Color get themeAccent => const {
        '奶油粉': Color(0xFFF06A93), '蜜桃橙': Color(0xFFF08A4B),
        '柠檬黄': Color(0xFFE0A81C), '樱花粉': Color(0xFFF28BB4),
        '玫瑰红': Color(0xFFE5486C), '薰衣草': Color(0xFF9B8CF2),
        '葡萄紫': Color(0xFF8B5CF6), '天空蓝': Color(0xFF4A90D9),
        '海盐蓝': Color(0xFF2AA8B5), '薄荷绿': Color(0xFF3FA97C),
        '抹茶绿': Color(0xFF7BA23F), '可可棕': Color(0xFFA9744F),
      }[themeName] ?? const Color(0xFFF06A93);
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
  /// 365 天一轮循环: 满 365 不结束, 第 366 天进入第 2 年新一轮,
  /// 里程碑每轮重新发放 (第 2 年满 365 天再得 520), 累计天数不清零。
  int get checkinCycle => coupleStreak <= 0 ? 0 : (coupleStreak - 1) ~/ 365;
  int get streakInCycle => coupleStreak - checkinCycle * 365;
  int get nextMilestoneDay {
    for (final d in milestones.keys) {
      if (streakInCycle < d) return d;
    }
    return 365;
  }
  bool milestoneClaimed(int day) =>
      claimedMilestones.contains('ms-$checkinCycle-$day') ||
      (checkinCycle == 0 && claimedMilestones.contains('ms-$day'));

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
    for (var cycle = 0; cycle <= checkinCycle; cycle++) {
      for (final e in milestones.entries) {
        final k = 'ms-$cycle-${e.key}';
        final oldK = 'ms-${e.key}';
        if (coupleStreak >= cycle * 365 + e.key &&
            !claimedMilestones.contains(k) &&
            !(cycle == 0 && claimedMilestones.contains(oldK))) {
          claimedMilestones.add(k);
          gained += e.value;
        }
      }
    }
    if (gained > 0) {
      points += gained;
      return '双方都签到啦 +$gained 积分 · 连续 $coupleStreak 天';
    }
    return null;
  }
  /// 补签昨天: Aimely Plus 免费 / 补签卡 / 50积分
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
  /// 积分兑换顺序: 30分=抽奖次数 / 50分=补签卡 / 520分=Aimely Plus 30天。直接抽50分一次, 先换次数更划算。
  String exchangePoints(String kind) {
    switch (kind) {
      case 'lottery':
        if (points < 30) return '积分不够30';
        points -= 30;
        lotteryTickets++;
        notifyListeners(); save();
        return '兑换成功，抽奖次数 +1（现有 $lotteryTickets 次）';
      case 'makeup':
        if (points < 50) return '积分不够50';
        points -= 50;
        makeupCards++;
        notifyListeners(); save();
        return '兑换成功, 补签卡 +1 (现有 $makeupCards 张)';
      case 'month':
        if (points < 520) return '积分不够520';
        points -= 520;
        _grantMemberDays(30);
        notifyListeners(); save();
        return '兑换成功，Aimely Plus 已开通 30 天，两个人一起生效';
      default:
        return '未知兑换项';
    }
  }

  void addDiary(String text) {
    final e = {'id': '${DateTime.now().millisecondsSinceEpoch}',
      'author': displayMe, 'day': todayKey, 'text': text};
    diary.add(e);
    notifyListeners(); save();
    if (bound) SyncService.I.publish({'type': 'diary', 'entry': e});
  }

  void addWish(String text) {
    final w = {'id': '${DateTime.now().millisecondsSinceEpoch}',
      'text': text, 'done': false};
    wishes.add(w);
    notifyListeners(); save();
    if (bound) SyncService.I.publish({'type': 'wish', 'wish': w});
  }

  void toggleWish(String id) {
    for (final w in wishes) {
      if (w['id'] == id) w['done'] = w['done'] != true;
    }
    notifyListeners(); save();
    if (bound) {
      SyncService.I.publish({'type': 'wish_state', 'wishes': wishes});
    }
  }

  void sendReconcile() {
    timeline.add(ChatItem('对不起，我们和好吧', mine: true,
        time: _hhmm(DateTime.now())));
    notifyListeners(); save();
    SyncService.I.publish({'type': 'reconcile'});
    SyncService.I.publishChat('对不起，我们和好吧');
  }


  void publishJar() {
    if (bound) {
      SyncService.I.publish({'type': 'jar', 'goal': jarGoalName,
        'target': jarTarget, 'saved': jarSaved, 'days': jarDays.toList()});
    }
  }

  String jarDeposit(int amount) {
    if (amount <= 0) return '填一个大于 0 的金额';
    jarSaved += amount;
    jarDays.add(todayKey);
    notifyListeners(); save(); publishJar();
    return '存入 ¥$amount，离目标又近一步';
  }

  void setJarGoal(String name, int target) {
    jarGoalName = name;
    jarTarget = target;
    notifyListeners(); save(); publishJar();
  }

  // ---- 头像 / 情侣相册 / 100件小事 ----
  String myAvatarB64 = ''; // 我的头像缩略图(jpeg base64), 同步给对方
  String partnerAvatarB64 = ''; // 对方头像缩略图
  // 头像字节缓存: 地址不变不重解码, 5秒轮询 notifyListeners 不再闪烁
  String _myAvatarCacheKey = '';
  Uint8List? _myAvatarCache;
  String _partnerAvatarCacheKey = '';
  Uint8List? _partnerAvatarCache;
  Uint8List? get myAvatarBytes {
    if (_myAvatarCacheKey != myAvatarB64) {
      _myAvatarCacheKey = myAvatarB64;
      _myAvatarCache = _decodeB64(myAvatarB64);
    }
    return _myAvatarCache;
  }
  Uint8List? get partnerAvatarBytes {
    if (!bound) return null;
    if (_partnerAvatarCacheKey != partnerAvatarB64) {
      _partnerAvatarCacheKey = partnerAvatarB64;
      _partnerAvatarCache = _decodeB64(partnerAvatarB64);
    }
    return _partnerAvatarCache;
  }
  static Uint8List? _decodeB64(String v) {
    if (v.isEmpty) return null;
    try {
      return base64Decode(v);
    } catch (_) {
      return null;
    }
  }

  final List<AlbumPhoto> album = [];
  final Set<String> deletedPhotoIds = {};
  final Set<String> todoDone = {}; // 预置 p0..p99 + 自定义 id
  final Set<String> todoDeleted = {}; // 删掉的预置/自定义 id
  final List<TodoCustom> todoCustom = [];

  /// 积分抽奖: 优先用抽奖次数, 否则扣50积分; 返回奖品下标, -1=不够
  int startLottery() {
    if (lotteryTickets > 0) {
      lotteryTickets--;
    } else if (points >= lotteryCostPoints) {
      points -= lotteryCostPoints;
    } else {
      return -1;
    }
    notifyListeners();
    save();
    var roll = Random.secure().nextInt(100);
    for (var i = 0; i < lotteryPrizes.length; i++) {
      if (roll < lotteryPrizes[i].$2) return i;
      roll -= lotteryPrizes[i].$2;
    }
    return 3; // 差一点点兜底
  }

  String applyLotteryPrize(int index) {
    String msg;
    switch (index) {
      case 0:
        _grantMemberDays(1);
        msg = '抽中 Aimely Plus 1天，已开通，两个人一起生效';
        break;
      case 5:
        _grantMemberDays(3);
        msg = '抽中 Aimely Plus 3天，已开通，两个人一起生效';
        break;
      case 11:
        _grantMemberDays(7);
        msg = '抽中 Aimely Plus 7天，已开通，两个人一起生效';
        break;
      case 4:
        themeTrialUntil = DateTime.now().add(const Duration(days: 3));
        msg = '抽中专属主题体验3天，去主题页选一个喜欢的吧';
        break;
      case 7:
        frameTrialUntil = DateTime.now().add(const Duration(days: 3));
        msg = '抽中专属相框体验3天，去相册看看效果吧';
        break;
      case 8:
        doubleCards += 1;
        msg = '抽中双倍积分卡，明天签到积分翻倍（现有 $doubleCards 张）';
        break;
      case 9:
        coupleTitleLevel = (coupleTitleLevel + 1).clamp(1, coupleTitles.length);
        coupleTitle = coupleTitles[coupleTitleLevel - 1];
        msg = '抽中成就徽章「$coupleTitle Lv.$coupleTitleLevel」，去我的页成就图鉴看进度';
        break;
      case 10:
        lotteryTickets += 1;
        msg = '抽中抽奖次数1次，已到账（现有 $lotteryTickets 次）';
        break;
      case 1:
        makeupCards += 1;
        msg = '抽中补签卡1张，已到账（现有 $makeupCards 张）';
        break;
      case 6:
        makeupCards += 2;
        msg = '抽中补签卡2张，已到账（现有 $makeupCards 张）';
        break;
      case 2:
        points += 20;
        msg = '抽中积分20，已到账（现有 $points 积分）';
        break;
      case 3:
        msg = '差一点点就中啦，好运正在路上，明天打卡攒够积分再来试试';
        break;
      default:
        msg = '差一点点就中啦，好运正在路上，明天打卡攒够积分再来试试';
    }
    notifyListeners();
    save();
    return msg;
  }

  void _grantMemberDays(int days) {
    final now = DateTime.now();
    final base = (memberUntil != null && memberUntil!.isAfter(now))
        ? memberUntil!
        : now;
    memberUntil = base.add(Duration(days: days));
    if (memberPlan.isEmpty) memberPlan = 'month';
    if (bound) {
      SyncService.I.publish({
        'type': 'member',
        'plan': memberPlan,
        'memberUntil': memberUntil!.toIso8601String(),
      });
    }
  }

  final List<String> messages = [];
  String? todayDish;
  // 今天吃什么投票: 每人每天1票, 可改票不能刷票, 双人同步
  String myVote = '';
  String myVoteDay = '';
  String partnerVote = '';
  String partnerVoteDay = '';
  String get myVoteToday => myVoteDay == todayKey ? myVote : '';
  String get partnerVoteToday =>
      partnerVoteDay == todayKey ? partnerVote : '';
  int voteCount(String dish) =>
      (myVoteToday == dish ? 1 : 0) + (partnerVoteToday == dish ? 1 : 0);
  String castVote(String dish) {
    if (myVoteToday == dish) return '你今天已经投「$dish」啦，每人每天只能投1票';
    final changed = myVoteToday.isNotEmpty;
    myVote = dish;
    myVoteDay = todayKey;
    notifyListeners();
    save();
    publishVote();
    return changed ? '已改投「$dish」' : '已投「$dish」，等 Ta 也来投';
  }

  void publishVote() {
    if (coupleCode.isEmpty || myVoteToday.isEmpty) return;
    SyncService.I.publish(
        {'type': 'food_vote', 'dish': myVoteToday, 'day': todayKey});
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
  /// 在一起天数: 按自然日算 (在一起当天=第1天), 不受时分秒影响
  int get days => startDay == null
      ? 0
      : _dateOnly(DateTime.now()).difference(_dateOnly(startDay!)).inDays + 1;
  /// 距下一个整百天: 正好整百天当天=0 (旧版算成还有100天)
  int get to100 => days <= 0 ? 0 : (100 - days % 100) % 100;
  int get nextHundredDay => days + to100;
  int? get toAnniversary {
    if (startDay == null) return null;
    final today = _dateOnly(DateTime.now());
    DateTime anniv(int year) {
      // 2月29日在一起: 非闰年按2月28日过周年
      var day = startDay!.day;
      if (startDay!.month == 2 && day == 29 &&
          DateTime(year, 3, 1).subtract(const Duration(days: 1)).day != 29) {
        day = 28;
      }
      return DateTime(year, startDay!.month, day);
    }
    var next = anniv(today.year);
    if (next.isBefore(today)) next = anniv(today.year + 1);
    return next.difference(today).inDays; // 周年当天=0
  }

  static String _randomCode() =>
      (100000 + Random.secure().nextInt(900000)).toString();

  void _notifyIfBackground(String text) {
    final st = WidgetsBinding.instance.lifecycleState;
    if (st != null && st != AppLifecycleState.resumed) {
      AimelyKeepAlive.showMessage(displayTa, text);
    }
  }

  /// 新聊天提醒: 后台弹系统通知; 前台不在消息页弹通知+未读红点
  void _notifyChat(String text) {
    final st = WidgetsBinding.instance.lifecycleState;
    final bg = st != null && st != AppLifecycleState.resumed;
    if (bg || shellTab != 1) {
      AimelyKeepAlive.showMessage(displayTa, text);
    }
    if (shellTab != 1) unreadChat++;
  }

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
    // 存量去重: 旧版签到等报备没带 mid, 三通道各加一条同文案同时间
    // (如同一分钟三条「已签到打卡」)。同文案+同时间的报备只留第一条;
    // 带 mid 的按 mid 去重。聊天消息不动。
    {
      final seenReport = <String>{};
      timeline.removeWhere((e) {
        if (!e.isReport) return false;
        final k = e.mid.isNotEmpty ? 'mid|${e.mid}' : 'txt|${e.time}|${e.text}';
        return !seenReport.add(k);
      });
    }
    myCode = p.getString('myCode') ?? '';
    myCodeAt = p.getInt('myCodeAt') ?? 0;
    if (myCode.isEmpty) {
      myCode = _randomCode();
      myCodeAt = DateTime.now().millisecondsSinceEpoch;
      await p.setString('myCode', myCode);
    await p.setInt('myCodeAt', myCodeAt);
      await p.setInt('myCodeAt', myCodeAt);
    }
    coupleCode = p.getString('coupleCode') ?? '';
    _lastCoupleCode = p.getString('lastCoupleCode') ?? '';
    // 旧版点「发给 Ta」就把 coupleCode 设成自己的码假装已绑定:
    // 迁移时 coupleCode==myCode 的一律先算等待确认, 对方下次打开 App
    // 在频道里出现即自动确认; 输入过对方码的(coupleCode!=myCode)算已确认。
    partnerConfirmed = p.getBool('partnerConfirmed') ??
        (coupleCode.isNotEmpty && coupleCode != myCode);
    _welcomeEmailSentFor = p.getString('welcomeEmailSentFor') ?? '';
    accountBanned = p.getBool('accountBanned') ?? false;
    banReason = p.getString('banReason') ?? '';
    bannedAt = p.getString('bannedAt') ?? '';
    appealStatus = p.getString('appealStatus') ?? '';
    appealReviewNote = p.getString('appealReviewNote') ?? '';
    partnerPhone = p.getString('partnerPhone') ?? '';
    myGender = p.getString('myGender') ?? 'secret';
    partnerGender = p.getString('partnerGender') ?? '';
    taCall = p.getString('taCall') ?? '';
    myCall = p.getString('myCall') ?? '';
    partnerCallMe = p.getString('partnerCallMe') ?? '';
    myBirthday = p.getString('myBirthday') ?? '';
    partnerBirthday = p.getString('partnerBirthday') ?? '';
    myCity = p.getString('myCity') ?? '';
    mySignature = p.getString('mySignature') ?? '';
    myMood = p.getString('myMood') ?? ''; myMoodDay = p.getString('myMoodDay') ?? '';
    partnerMood = p.getString('partnerMood') ?? ''; partnerMoodDay = p.getString('partnerMoodDay') ?? '';
    dailyLine = p.getString('dailyLine') ?? ''; dailyLineDay = p.getString('dailyLineDay') ?? '';
    meetDay = p.getString('meetDay') ?? ''; partnerDailyLine = p.getString('partnerDailyLine') ?? ''; partnerLineDay = p.getString('partnerLineDay') ?? '';
    quizMyQ = p.getString('quizMyQ') ?? ''; quizMyA = p.getString('quizMyA') ?? '';
    quizTaQ = p.getString('quizTaQ') ?? ''; quizTaA = p.getString('quizTaA') ?? '';
    truthMyQ = p.getString('truthMyQ') ?? ''; truthTaQ = p.getString('truthTaQ') ?? '';
    truthTaA = p.getString('truthTaA') ?? ''; truthMyA = p.getString('truthMyA') ?? '';
    inviteCode = p.getString('inviteCode') ?? ''; inviteRedeemed = p.getBool('inviteRedeemed') ?? false;
    checked.addAll(p.getStringList('checked') ?? []);
    points = p.getInt('points') ?? 0;
    makeupCards = p.getInt('makeupCards') ?? 0;
    lotteryTickets = p.getInt('lotteryTickets') ?? 0;
    monthCardQuals = p.getInt('monthCardQuals') ?? 0;
    memberPlan = p.getString('memberPlan') ?? '';
    final mu = p.getString('memberUntil');
    memberUntil = mu == null ? null : DateTime.tryParse(mu);
    myCheckins.addAll(p.getStringList('myCheckins') ?? []);
    partnerCheckins.addAll(p.getStringList('partnerCheckins') ?? []);
    claimedMilestones.addAll(p.getStringList('claimedMilestones') ?? []);
    claimedTasks.addAll(p.getStringList('claimedTasks') ?? []);
    try {
      diary.addAll((jsonDecode(p.getString('diary') ?? '[]') as List)
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
      wishes.addAll((jsonDecode(p.getString('wishes') ?? '[]') as List)
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
    } catch (_) {}
    jarGoalName = p.getString('jarGoalName') ?? '一起去旅行';
    jarTarget = p.getInt('jarTarget') ?? 5200;
    jarSaved = p.getInt('jarSaved') ?? 0;
    jarDays.addAll(p.getStringList('jarDays') ?? []);
    themeName = p.getString('themeName') ?? '奶油粉';
    if (!themeNames.contains(themeName)) themeName = '奶油粉';
    albumFrame = p.getString('albumFrame') ?? '无相框';
    if (!['无相框','爱心贴纸','星星贴纸','彩虹相框'].contains(albumFrame)) albumFrame = '无相框';
    todayDish = p.getString('dish');
    myVote = p.getString('myVote') ?? '';
    myVoteDay = p.getString('myVoteDay') ?? '';
    partnerVote = p.getString('partnerVote') ?? '';
    partnerVoteDay = p.getString('partnerVoteDay') ?? '';
    myAvatarB64 = p.getString('myAvatarB64') ?? '';
    partnerAvatarB64 = p.getString('partnerAvatarB64') ?? '';
    todoDone.addAll(p.getStringList('todoDone') ?? []);
    todoDeleted.addAll(p.getStringList('todoDeleted') ?? []);
    try {
      final raw = p.getString('todoCustom');
      if (raw != null) {
        todoCustom.addAll((jsonDecode(raw) as List)
            .map((e) => TodoCustom.fromJson(e as Map<String, dynamic>)));
      }
    } catch (_) {}
    _stepBaseline = p.getInt('stepBaseline') ?? -1;
    _stepBaselineDay = p.getString('stepBaselineDay') ?? '';
    mySteps = p.getInt('mySteps');
    myWeather = p.getString('myWeather') ?? '';
    try {
      final raw = p.getString('myTrack');
      if (raw != null) {
        myTrack.addAll((jsonDecode(raw) as List)
            .map((e) => Map<String, dynamic>.from(e as Map)));
      }
      final raw2 = p.getString('partnerTrack');
      if (raw2 != null) {
        partnerTrack.addAll((jsonDecode(raw2) as List)
            .map((e) => Map<String, dynamic>.from(e as Map)));
      }
    } catch (_) {}
    _loadAlbum();
    _startPedometer();
    // 读全部 tg_ 开关 (含旧版动态加的键, 旧版只读初始表导致开关不持久)
    for (final key in p.getKeys()) {
      if (key.startsWith('tg_')) {
        toggles[key.substring(3)] = p.getBool(key) ?? false;
      }
    }
    // 旧版「语音播报」开关迁移到「录音播报」, 已同意的不丢
    if (!p.containsKey('tg_录音播报') && (toggles['语音播报'] ?? false)) {
      toggles['录音播报'] = true;
    }
    for (final k in consentKeys) {
      partnerConsent[k] = p.getBool('pc_$k') ?? false;
      if (p.containsKey('tg_$k')) _consentLocalSet = true;
    }
    if (!(partnerConsent['录音播报'] ?? false) &&
        (p.getBool('pc_语音播报') ?? false)) {
      partnerConsent['录音播报'] = true;
    }
    unreadChat = p.getInt('unreadChat') ?? 0;
    partnerReadUpToTs = p.getInt('partnerReadUpToTs') ?? 0;
    partnerReadAt = p.getInt('partnerReadAt') ?? 0;
    coupleTitle = p.getString('coupleTitle') ?? '';
    coupleTitleLevel = p.getInt('coupleTitleLevel') ?? 0;
    partnerCoupleTitle = p.getString('partnerCoupleTitle') ?? '';
    equippedTitleId = p.getString('equippedTitleId') ?? '';
    seenAchievements.addAll(p.getStringList('seenAchievements') ?? []);
    _achievementsSeeded = p.getBool('achievementsSeeded') ?? false;
    _syncCursor = p.getInt('syncCursor') ?? 0;
    _syncCursorInit = p.getBool('syncCursorInit') ?? false;
    // 历史消息看不到自愈: 本地时间线为空但游标已推进时回退重拉近7天,
    // 旧版游标推进后事件被跳过, 历史永久丢失; 去重键也清, 否则补不回来
    if (timeline.isEmpty && _syncCursor > 0 && coupleCode.isNotEmpty) {
      _syncCursor = 0;
      _syncCursorInit = false;
      timelineKeys.clear();
    }
    _syncRewindDone = p.getBool('syncRewindV1528') ?? false;
    myWifi = ''; // 网络状态不持久化, 旧 WiFi 名不许冒充实时
    p.remove('myWifi');
    _lastOpenReportAt = p.getInt('lastOpenReportAt') ?? 0;
    _lastAppOpenStart = p.getInt('lastAppOpenStart') ?? 0;
    if (!_syncRewindDone && _syncCursor > 0) {
      // v1.5.25 首次拉取把事件类(聊天)跳过却推进游标, 对方离线/
      // 升级期间发的聊天永久漏收。回退一段重拉, seenMids 去重。
      _syncCursor = _syncCursor > 300 ? _syncCursor - 300 : 0;
      _syncCursorInit = false;
    }
    seenMids.addAll(p.getStringList('seenMids') ?? []);
    if (timeline.isNotEmpty) {
      timelineKeys.addAll(p.getStringList('timelineKeys') ?? []);
      // 时间线里已有的报备 mid 回填去重键; 旧版签到消息没 mid,
      // 今天已显示过「已签到打卡」就种下今日键, 重启不再补第二条
      timelineKeys.addAll(
          timeline.where((e) => e.mid.isNotEmpty).map((e) => e.mid));
      if (partnerCheckedToday &&
          timeline.any((e) => e.isReport && e.text.endsWith('已签到打卡'))) {
        timelineKeys.add('rcheckin|$todayKey');
      }
    }
    declinedConsent.addAll(p.getStringList('declinedConsent') ?? []);
    // 后台守护默认开 (已绑定时): 旧版默认关, 关 App 就收不到推送。
    // 用户在授权中心手动关过则尊重 (keepAliveOn 已存 false 且 keepAliveSet=true)
    keepAliveOn = p.getBool('keepAliveOn') ?? bound;
    if (keepAliveOn) {
      Permission.notification.request();
      AimelyKeepAlive.start();
    }
    try {
      geofences.addAll((jsonDecode(p.getString('geofences') ?? '[]') as List)
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
      deletedGeofenceIds.addAll(p.getStringList('deletedGeofenceIds') ?? []);
      partnerUsage = Map<String, dynamic>.from(
          jsonDecode(p.getString('partnerUsage') ?? '{}') as Map);
      partnerCalls = (jsonDecode(p.getString('partnerCalls') ?? '[]') as List)
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {}
    loaded = true;
    if (!_achievementsSeeded) {
      // 升级迁移: 已解锁成就静默入图鉴, 不连环弹窗
      seenAchievements.addAll(
          coupleTitleCatalog.where(titleUnlocked).map((e) => e.id));
      _achievementsSeeded = true;
      save();
    }
    if (coupleCode.isEmpty &&
        (timeline.isNotEmpty || _lastCoupleCode.isNotEmpty)) {
      // 存量迁移: 旧版解绑不清数据, 在一起日期/相册/小事/已领任务等
      // 残留会让未绑定也能领纪念日等情侣任务积分。曾绑定过且现未绑定,
      // 情侣空间数据全清 (首次登记未绑定、从未绑过的用户不受影响)。
      _clearCoupleSpaceData();
      save();
    }
    refreshReminders();
    notifyListeners();
    _initAuth();
    fetchOfficial();
    _startSync();
    refreshMyStatus(report: true);
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('keepAliveOn', keepAliveOn);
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
    await p.setString('lastCoupleCode', _lastCoupleCode);
    await p.setBool('partnerConfirmed', partnerConfirmed);
    await p.setString('welcomeEmailSentFor', _welcomeEmailSentFor);
    await p.setBool('accountBanned', accountBanned);
    await p.setString('banReason', banReason);
    await p.setString('bannedAt', bannedAt);
    await p.setString('appealStatus', appealStatus);
    await p.setString('appealReviewNote', appealReviewNote);
    await p.setString('partnerPhone', partnerPhone);
    await p.setString('myGender', myGender);
    await p.setString('partnerGender', partnerGender);
    await p.setString('taCall', taCall);
    await p.setString('myCall', myCall);
    await p.setString('partnerCallMe', partnerCallMe);
    await p.setString('myBirthday', myBirthday);
    await p.setString('partnerBirthday', partnerBirthday);
    await p.setString('myCity', myCity);
    await p.setString('mySignature', mySignature);
    await p.setString('myMood', myMood); await p.setString('myMoodDay', myMoodDay);
    await p.setString('partnerMood', partnerMood); await p.setString('partnerMoodDay', partnerMoodDay);
    await p.setString('dailyLine', dailyLine); await p.setString('dailyLineDay', dailyLineDay);
    await p.setString('meetDay', meetDay); await p.setString('partnerDailyLine', partnerDailyLine); await p.setString('partnerLineDay', partnerLineDay);
    await p.setString('quizMyQ', quizMyQ); await p.setString('quizMyA', quizMyA);
    await p.setString('quizTaQ', quizTaQ); await p.setString('quizTaA', quizTaA);
    await p.setString('truthMyQ', truthMyQ); await p.setString('truthTaQ', truthTaQ);
    await p.setString('truthTaA', truthTaA); await p.setString('truthMyA', truthMyA);
    await p.setString('inviteCode', inviteCode); await p.setBool('inviteRedeemed', inviteRedeemed);
    await p.setStringList('checked', checked.toList());
    await p.setInt('points', points);
    await p.setInt('makeupCards', makeupCards);
    await p.setInt('lotteryTickets', lotteryTickets);
    await p.setInt('monthCardQuals', monthCardQuals);
    await p.setString('memberPlan', memberPlan);
    if (memberUntil != null) {
      await p.setString('memberUntil', memberUntil!.toIso8601String());
    } else {
      await p.remove('memberUntil');
    }
    await p.setStringList('myCheckins', myCheckins.toList());
    await p.setStringList('partnerCheckins', partnerCheckins.toList());
    await p.setStringList('claimedMilestones', claimedMilestones.toList());
    await p.setStringList('claimedTasks', claimedTasks.toList());
    await p.setString('diary', jsonEncode(diary));
    await p.setString('wishes', jsonEncode(wishes));
    await p.setString('jarGoalName', jarGoalName);
    await p.setInt('jarTarget', jarTarget);
    await p.setInt('jarSaved', jarSaved);
    await p.setStringList('jarDays', jarDays.toList());
    await p.setString('themeName', themeName);
    await p.setString('albumFrame', albumFrame);
    if (todayDish != null) await p.setString('dish', todayDish!);
    await p.setString('myVote', myVote);
    await p.setString('myVoteDay', myVoteDay);
    await p.setString('partnerVote', partnerVote);
    await p.setString('partnerVoteDay', partnerVoteDay);
    await p.setInt('stepBaseline', _stepBaseline);
    await p.setString('stepBaselineDay', _stepBaselineDay);
    if (mySteps != null) await p.setInt('mySteps', mySteps!);
    await p.setString('myWeather', myWeather);
    await p.setString('myTrack', jsonEncode(myTrack));
    await p.setString('partnerTrack', jsonEncode(partnerTrack));
    await p.setString('myAvatarB64', myAvatarB64);
    await p.setString('partnerAvatarB64', partnerAvatarB64);
    await p.setStringList('todoDone', todoDone.toList());
    await p.setStringList('todoDeleted', todoDeleted.toList());
    await p.setString(
        'todoCustom', jsonEncode(todoCustom.map((e) => e.toJson()).toList()));
    for (final e in toggles.entries) {
      await p.setBool('tg_${e.key}', e.value);
    }
    for (final k in consentKeys) {
      await p.setBool('pc_$k', partnerConsent[k] ?? false);
    }
    await p.setInt('unreadChat', unreadChat);
    await p.setInt('partnerReadUpToTs', partnerReadUpToTs);
    await p.setInt('partnerReadAt', partnerReadAt);
    await p.setString('coupleTitle', coupleTitle);
    await p.setInt('coupleTitleLevel', coupleTitleLevel);
    await p.setString('partnerCoupleTitle', partnerCoupleTitle);
    await p.setString('equippedTitleId', equippedTitleId);
    await p.setStringList('seenAchievements', seenAchievements.toList());
    await p.setBool('achievementsSeeded', _achievementsSeeded);
    await p.setInt('syncCursor', _syncCursor);
    await p.setBool('syncCursorInit', _syncCursorInit);
    await p.setBool('syncRewindV1528', true);
    await p.remove('myWifi');
    await p.setInt('lastOpenReportAt', _lastOpenReportAt);
    await p.setInt('lastAppOpenStart', _lastAppOpenStart);
    await p.setStringList('seenMids', seenMids.toList());
    await p.setStringList('timelineKeys', timelineKeys.toList());
    await p.setStringList('declinedConsent', declinedConsent.toList());
    await p.setString('geofences', jsonEncode(geofences));
    await p.setStringList('deletedGeofenceIds', deletedGeofenceIds.toList());
    await p.setString('partnerUsage', jsonEncode(partnerUsage));
    await p.setString('partnerCalls', jsonEncode(partnerCalls));
    _persistUiSeen();
    _syncToAccount();
  }

  SupabaseClient? get _sb {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// 退出登录: 清掉本机全部账号/情侣数据, 换账号不串资料。
  /// 服务端资料(账号 metadata/积分/会员)不动, 重新登录自动恢复。
  Future<String> deleteMyData() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再删除';
    try {
      await sb.rpc('delete_my_data');
      // 服务端删了, 本机共享副本也必须清掉, 否则界面还看得到、
      // 下次同步还会把日记/愿望/相册清单重新发给对方, 等于没删。
      // 账号资料、绑定、积分、会员保留。
      partnerUsage = {}; partnerCalls = [];
      for (final k in consentKeys) { toggles[k] = false; partnerConsent[k] = false; }
      geofences.clear();
      timeline.clear(); diary.clear(); wishes.clear();
      myCheckins.clear(); partnerCheckins.clear(); checked.clear();
      myTrack.clear(); partnerTrack.clear();
      todoDone.clear(); todoDeleted.clear(); todoCustom.clear();
      jarSaved = 0; jarDays.clear();
      partnerWifi = ''; partnerNetwork = ''; partnerBattery = null;
      partnerCharging = false; partnerLat = null; partnerLng = null;
      partnerSteps = null; partnerWeather = ''; partnerOnline = false;
      partnerMood = ''; partnerMoodDay = '';
      partnerDailyLine = ''; partnerLineDay = '';
      todayDish = null; myVote = ''; myVoteDay = '';
      partnerVote = ''; partnerVoteDay = '';
      quizMyQ = ''; quizMyA = ''; quizTaQ = ''; quizTaA = '';
      truthMyQ = ''; truthTaQ = ''; truthTaA = ''; truthMyA = '';
      partnerReadUpToTs = 0; partnerReadAt = 0;
      for (final p in album.toList()) {
        try { await deletePhotoBytes(p.id); } catch (_) {}
      }
      album.clear(); deletedPhotoIds.clear();
      await _saveAlbum();
      notifyListeners(); save();
      return '共享数据已删除，敏感共享已全部关闭';
    } catch (e) {
      return _serverErr(e);
    }
  }

  Future<String> deleteMyAccount() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再注销';
    try {
      // 注销冷静期 7 天: 申请后立即解绑停同步、会员积分冻结,
      // 冷静期内重新登录可取消, 期满服务端自动真删
      await sb.rpc('request_account_deletion');
    } catch (e) {
      return _serverErr(e);
    }
    _clearCoupleSpaceData();
    await signOutAndClear();
    return '已申请注销，7 天冷静期后账号将被删除；冷静期内重新登录可取消注销';
  }

  /// 登录后查注销冷静期状态, 待注销时弹窗让用户决定继续使用(取消注销)或退出
  Future<void> checkDeletionStatus() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    try {
      final data = await sb.rpc('my_deletion_status');
      if (data is Map && data['pending'] == true) {
        deletionPending = true;
        deletionDeleteAfter = '${data['deleteAfter'] ?? ''}';
        SyncService.I.stop();
        notifyListeners();
        if (!_deletionPromptShown) {
          _deletionPromptShown = true;
          final ctx = navKey.currentContext;
          if (ctx != null && ctx.mounted) {
            final keep = await showDialog<bool>(
              context: ctx,
              barrierDismissible: false,
              builder: (c) => AlertDialog(
                title: const Text('注销进行中'),
                content: Text('你的账号正在注销冷静期内，'
                    '将于 ${deletionDeleteAfter.length >= 10 ? deletionDeleteAfter.substring(0, 10) : deletionDeleteAfter} 删除。'
                    '继续使用将取消注销，账号、会员与积分恢复正常。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('退出登录')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('继续使用，取消注销')),
                ],
              ),
            );
            if (keep == true) {
              try {
                await sb.rpc('cancel_account_deletion');
                deletionPending = false;
                deletionDeleteAfter = '';
                _deletionPromptShown = false;
                notifyListeners();
                checkBindingStatus();
                syncServerAssets(force: true);
              } catch (_) {}
            } else {
              _deletionPromptShown = false;
              await signOutAndClear();
            }
          }
        }
      } else {
        deletionPending = false;
        deletionDeleteAfter = '';
      }
    } catch (_) {}
  }

  Future<void> signOutAndClear() async {
    await _persistUiSeen();
    try { await _sb?.auth.signOut(); } catch (_) {}
    qqBound = null;
    _consentServerSynced = false;
    _uiSeenAccountId = '';
    _uiSeenLoaded = false;
    declinedConsent.clear();
    seenMids.clear();
    _achievementsSeeded = false;
    _achievementSeedPending = false;
    _accountSyncTimer?.cancel();
    SyncService.I.stop();
    accountEmail = ''; accountUserId = ''; _welcomeEmailSentFor = '';
    accountBanned = false; banReason = ''; bannedAt = '';
    appealStatus = ''; appealReviewNote = '';
    me = ''; ta = ''; myGender = 'secret'; partnerGender = '';
    taCall = ''; myCall = ''; partnerCallMe = '';
    myBirthday = ''; partnerBirthday = ''; myCity = ''; mySignature = '';
    myMood = ''; myMoodDay = ''; partnerMood = ''; partnerMoodDay = '';
    dailyLine = ''; dailyLineDay = ''; meetDay = ''; partnerDailyLine = ''; partnerLineDay = '';
    inviteCode = ''; inviteRedeemed = false;
    quizMyQ = ''; quizMyA = ''; quizTaQ = ''; quizTaA = '';
    truthMyQ = ''; truthTaQ = ''; truthTaA = ''; truthMyA = '';
    startDay = null; coupleCode = ''; partnerConfirmed = false; partnerPhone = '';
    myCode = _randomCode(); myCodeAt = DateTime.now().millisecondsSinceEpoch;
    partnerWifi = ''; partnerNetwork = ''; partnerBattery = null; partnerCharging = false;
    partnerLat = null; partnerLng = null; partnerSteps = null; partnerWeather = '';
    partnerOnline = false; syncConnected = false;
    _syncCursor = 0; _syncCursorInit = false; dbSyncOk = false;
    timeline.clear(); checked.clear();
    points = 0; makeupCards = 0; lotteryTickets = 0; monthCardQuals = 0;
    doubleCards = 0; coupleTitle = ''; coupleTitleLevel = 0; equippedTitleId = ''; partnerCoupleTitle = ''; seenAchievements.clear(); partnerReadUpToTs = 0; partnerReadAt = 0; themeTrialUntil = null; frameTrialUntil = null;
    memberPlan = ''; memberUntil = null;
    myCheckins.clear(); partnerCheckins.clear();
    claimedMilestones.clear(); claimedTasks.clear();
    diary.clear(); wishes.clear();
    jarGoalName = '一起去旅行'; jarTarget = 5200; jarSaved = 0; jarDays.clear();
    themeName = '奶油粉'; albumFrame = '无相框';
    todayDish = null; myVote = ''; myVoteDay = ''; partnerVote = ''; partnerVoteDay = '';
    myAvatarB64 = ''; partnerAvatarB64 = '';
    todoDone.clear(); todoDeleted.clear(); todoCustom.clear();
    myTrack.clear(); partnerTrack.clear(); album.clear(); deletedPhotoIds.clear(); _albumScope = '';
    for (final k in toggles.keys.toList()) { toggles[k] = false; }
    for (final k in consentKeys) { partnerConsent[k] = false; }
    final p = await SharedPreferences.getInstance();
    // 已处理提醒按账号保留 (uiSeen_*), 同账号重登不重复弹权限/成就;
    // 其余本机资料全清, 换账号不串
    final keepUiSeen = <String, String>{
      for (final k in p.getKeys().where((k) => k.startsWith('uiSeen_')))
        k: p.getString(k) ?? '',
    };
    await p.clear();
    for (final e in keepUiSeen.entries) {
      await p.setString(e.key, e.value);
    }
    await p.setString('myCode', myCode);
    await p.setInt('myCodeAt', myCodeAt);
    notifyListeners();
  }

  bool _lifecycleHooked = false;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 切回前台立刻查封禁状态 (后台定时器可能被系统暂停, 不能等下一分钟)
      checkAccountStatus();
      // 切回前台立刻自愈: 断了重连, 连着打招呼刷对方在线
      if (!accountBanned && coupleCode.isNotEmpty) {
        _startSync();
        SyncService.I.ensureConnected();
        _startRealtime();
        _pollSyncMessages();
        refreshMyStatus();
        syncConsentServer();
      }
      checkBindingStatus();
      syncServerAssets(force: true);
      refreshReminders();
    }
  }

  void _initAuth() {
    if (!_lifecycleHooked) {
      _lifecycleHooked = true;
      WidgetsBinding.instance.addObserver(this);
    }
    final sb = _sb;
    if (sb == null) return;
    accountEmail = sb.auth.currentUser?.email ?? '';
    accountUserId = sb.auth.currentUser?.id ?? '';
    _loadAlbum();
    // 启动立刻查封禁, 不等 auth 事件/1 分钟定时器 (封禁不生效反馈修复)
    checkAccountStatus();
    checkDeletionStatus();
    checkBindingStatus();
    // 每分钟查一次账号状态+资产: 后台封禁/直送会员不用重登, 1分钟内同步到 App
    _statusTimer ??= Timer.periodic(const Duration(seconds: 60), (_) async {
      // 同步自愈 + 在线过期判定(心跳30秒, 90秒没消息判离线)
      if (coupleCode.isNotEmpty) {
        SyncService.I.ensureConnected();
        _startRealtime();
        // 每分钟重新采集电量/WiFi/位置/天气再发心跳,
        // 旧版心跳只发启动时采集的旧值, 没采到就永远是空
        refreshMyStatus();
        syncConsentServer();
      }
      if (partnerOnline &&
          DateTime.now().millisecondsSinceEpoch - lastPartnerAt > 90000) {
        partnerOnline = false;
        notifyListeners();
      }
      if (_sb?.auth.currentUser == null) return;
      // 资产同步不排在绑定/账号检查后面串行等, 任一卡住不挡会员到账
      syncServerAssets();
      await checkAccountStatus();
      if (!accountBanned) {
        await checkBindingStatus();
        await syncPartnerCheckins();
        refreshReminders();
      }
    });
    sb.auth.onAuthStateChange.listen((data) {
      final newEmail = data.session?.user.email ?? '';
      final newUserId = data.session?.user.id ?? '';
      // 只在真换账号 (user_id 变) 时清本地缓存; 同账号绑定邮箱后
      // 邮箱变了但还是同一个人, 清相册/时间线会误伤。
      if (newUserId != accountUserId && accountUserId.isNotEmpty) {
        album.clear();
        deletedPhotoIds.clear();
        _albumScope = '';
        timeline.clear();
        timelineKeys.clear();
        seenMids.clear();
        partnerCheckins.clear();
        _syncCursor = 0;
        _syncCursorInit = false;
      }
      accountEmail = newEmail;
      accountUserId = newUserId;
      _loadAlbum();
      if (data.session != null) {
        _consentServerSynced = false;
        _uiSeenLoaded = false;
        _loadUiSeenFor(data.session!.user.id);
        refreshQqBound();
        syncConsentServer();
        _restoreFromAccount(data.session!.user);
        checkAccountStatus();
        checkDeletionStatus();
        checkBindingStatus();
        registerMyCode();
        syncServerAssets();
        syncProfileServer();
        reportAppVersion();
        fetchOfficial();
        // 只在刚登录成功时触发欢迎邮件; 会话恢复/刷新 token 不重复触发
        if (data.event == AuthChangeEvent.signedIn) {
          _maybeSendWelcomeEmail(data.session!.user);
        }
      }
      notifyListeners();
    });
    final u = sb.auth.currentUser;
    if (u != null) {
      // 已登录会话恢复: 只恢复资料, 不发欢迎邮件
      _loadUiSeenFor(u.id);
      refreshQqBound();
      syncConsentServer();
      _restoreFromAccount(u);
      checkAccountStatus();
      checkBindingStatus();
      syncServerAssets();
      reportAppVersion();
    }
  }

  /// 首次登录成功后发一封注册欢迎邮件 (只发一次, metadata 标记)
  /// 服务端也会查标记并写回; 这里成功后再写一次兜底。失败静默, 下次登录重试。
  Future<void> _maybeSendWelcomeEmail(User u) async {
    // QQ 合成邮箱收不到信, 别触发也别标记已发; 绑定真邮箱后 onEmailBound 再发
    if ((u.email ?? '').toLowerCase().endsWith('@qq.aimely.local')) return;
    if (_welcomeEmailChecking || _welcomeEmailSentFor == u.email) return;
    if (u.userMetadata?['welcomeEmailSent'] == true) {
      _welcomeEmailSentFor = u.email ?? '';
      save();
      return;
    }
    final sb = _sb;
    if (sb == null) return;
    _welcomeEmailChecking = true;
    try {
      final res = await sb.functions.invoke('welcome-email');
      final data = res.data;
      if (data is Map && data['ok'] == true) {
        // 本地先标记, 之后任何登录恢复都不再触发
        _welcomeEmailSentFor = u.email ?? '';
        save();
        try {
          // 带齐资料字段一起写, 避免 updateUser 覆盖掉其它 metadata
          await sb.auth.updateUser(UserAttributes(data: {
            'me': me,
            'myGender': myGender,
            'taCall': taCall,
            'myCall': myCall,
          'myBirthday': myBirthday,
          'myCity': myCity,
          'mySignature': mySignature,
            'myBirthday': myBirthday,
            'myCity': myCity,
            'mySignature': mySignature,
            'myCode': myCode,
            'coupleCode': coupleCode,
            'partnerConfirmed': partnerConfirmed,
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
    setStr('myBirthday', (v) => myBirthday = v);
    setStr('myCity', (v) => myCity = v);
    setStr('mySignature', (v) => mySignature = v);
    setStr('myCode', (v) => myCode = v);
    if (m['welcomeEmailSent'] == true &&
        _welcomeEmailSentFor != (u.email ?? '')) {
      _welcomeEmailSentFor = u.email ?? '';
      changed = true;
    }
    final cc = (m['coupleCode'] as String?)?.trim() ?? '';
    if (cc.isNotEmpty && cc != coupleCode) {
      coupleCode = cc;
      partnerConfirmed = m['partnerConfirmed'] == true;
      changed = true;
    } else if (cc.isNotEmpty && m['partnerConfirmed'] == true &&
        !partnerConfirmed) {
      partnerConfirmed = true;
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
          'partnerConfirmed': partnerConfirmed,
          if (_welcomeEmailSentFor.isNotEmpty) 'welcomeEmailSent': true,
        }));
      } catch (_) {}
    });
  }


  // ---- 服务端校验 (配对码登记 / 积分会员记账) ----
  String _serverErr(Object e) {
    final m = e.toString();
    if (m.contains('CODE_EXPIRED')) return '这个配对码已过期，让 Ta 重新生成一个';
    if (m.contains('CODE_NOT_FOUND')) return '这个配对码不存在，检查一下再输';
    if (m.contains('CODE_IS_MINE')) return '这是你自己的配对码，要输 Ta 的哦';
    if (m.contains('ALREADY_BOUND')) return '已经绑定过了，不能重复绑定';
    if (m.contains('CODE_TAKEN')) return '这个配对码已被占用，换一个试试';
    if (m.contains('POINTS_NOT_ENOUGH')) return '积分不够';
    if (m.contains('ACCOUNT_BANNED')) return '账号已被封禁，可在封禁页提交申诉';
    if (m.contains('NOT_LOGGED_IN')) return '先登录再操作';
    if (m.contains('NOT_BOUND')) return '绑定另一半后才能领取情侣任务';
    if (m.contains('REFUND_PENDING')) return '你有未处理完的退款，处理完才能注销账号';
    if (m.contains('MEMBER_REQUIRED')) return '这是 Aimely Plus 专属，开通后两个人一起生效';
    if (m.contains('CONSENT_REQUIRED')) return '双方都同意这个权限后才能用';
    if (m.contains('LOTTERY_DAILY_LIMIT')) return '今天抽奖次数用完啦，明天再来';
    if (m.contains('LOTTERY_EXCHANGE_DAILY_LIMIT')) return '今天用积分换抽奖次数已达上限，明天再换';
    if (m.contains('ALREADY_DRAWN')) return '这次抽奖已处理，别重复点啦';
    return '服务暂时不可用，稍后再试';
  }

  // 只在真变化时才赋值/通知/落盘: 会员页 5 秒轮询, 没变化也重建会让状态区一直抖
  bool _applyAssets(Object? data) {
    if (data is! Map) return false;
    var changed = false;
    void setInt(String key, int cur, void Function(int) f) {
      if (data[key] is num) {
        final v = (data[key] as num).toInt();
        if (v != cur) { f(v); changed = true; }
      }
    }
    setInt('points', points, (v) => points = v);
    setInt('makeupCards', makeupCards, (v) => makeupCards = v);
    setInt('lotteryTickets', lotteryTickets, (v) => lotteryTickets = v);
    setInt('lotteryDrawsToday', lotteryDrawsToday, (v) => lotteryDrawsToday = v);
    setInt('lotteryExchangesToday', lotteryExchangesToday,
        (v) => lotteryExchangesToday = v);
    // 已领任务/双方签到以服务端为准合并: 退出重登、换机后恢复,
    // 任务不重复领, 成就与365连续天数不归零
    if (data['claimedTasks'] is List) {
      final before = claimedTasks.length;
      claimedTasks.addAll(
          (data['claimedTasks'] as List).map((e) => e.toString()));
      if (claimedTasks.length != before) changed = true;
    }
    if (data['myCheckins'] is List) {
      final before = myCheckins.length;
      myCheckins.addAll((data['myCheckins'] as List).map((e) => e.toString()));
      if (myCheckins.length != before) changed = true;
    }
    if (data['partnerCheckins'] is List) {
      final before = partnerCheckins.length;
      partnerCheckins.addAll(
          (data['partnerCheckins'] as List).map((e) => e.toString()));
      if (partnerCheckins.length != before) changed = true;
    }
    if (data['lotteryInventory'] is Map) {
      final inv = Map<String, dynamic>.from(data['lotteryInventory'] as Map);
      final dc = (inv['doubleCards'] as num?)?.toInt() ?? 0;
      if (dc != doubleCards) { doubleCards = dc; changed = true; }
      final title = '${inv['title'] ?? ''}';
      if (title != coupleTitle) { coupleTitle = title; changed = true; }
      final tl = (inv['titleLevel'] as num?)?.toInt() ?? (title.isEmpty ? 0 : 1);
      if (tl != coupleTitleLevel) { coupleTitleLevel = tl; changed = true; }
      final eq = '${inv['equippedTitleId'] ?? ''}';
      if (eq.isNotEmpty && eq != equippedTitleId) { equippedTitleId = eq; changed = true; }
      final tt = DateTime.tryParse('${inv['themeTrialUntil'] ?? ''}');
      if (tt != themeTrialUntil) { themeTrialUntil = tt; changed = true; }
      final ft = DateTime.tryParse('${inv['frameTrialUntil'] ?? ''}');
      if (ft != frameTrialUntil) { frameTrialUntil = ft; changed = true; }
    }
    final plan = data['memberPlan'] as String?;
    final until = DateTime.tryParse('${data['memberUntil'] ?? ''}');
    if (data.containsKey('memberUntil') && until == null &&
        memberUntil != null) {
      memberUntil = null;
      memberPlan = '';
      changed = true;
    }
    if (until != null) {
      // plan 为空也不能挡住到期时间生效 (服务端已开通为准)
      final newPlan = (plan != null && plan.isNotEmpty) ? plan : 'month';
      if (newPlan != memberPlan) { memberPlan = newPlan; changed = true; }
      if (memberUntil == null || !until.isAtSameMomentAs(memberUntil!)) {
        memberUntil = until;
        changed = true;
      }
    }
    // 会员权益真执行: 过期/无会员时专属主题与相框自动回收,
    // 不能靠本地残留继续用 (旧版只在选择时拦截, 过期后一直生效)
    if (!canUseExclusiveTheme) {
      if (themeName != '奶油粉') {
        themeName = '奶油粉';
        AimelyPalette.apply(
            accent: themeAccent, bg: appBg, official: true);
        changed = true;
      }
    }
    if (!canUseExclusiveFrame && albumFrame != '无相框') {
      albumFrame = '无相框';
      changed = true;
    }
    if (_achievementSeedPending) {
      // 本机第一次见这个账号且服务端资产已到: 历史已解锁成就静默种子,
      // 之后真新解锁才弹 (退出重登/换机不连环弹旧成就)
      seenAchievements.addAll(
          coupleTitleCatalog.where(titleUnlocked).map((e) => e.id));
      _achievementsSeeded = true;
      _achievementSeedPending = false;
      changed = true;
    }
    if (changed) {
      notifyListeners();
      save();
      scheduleAchievementCheck();
    }
    return changed;
  }

  // 会员到账邮箱通知: 触发服务端发送队列里自己情侣码的待发邮件
  // (积分兑换/抽奖开通后立即调; 平时同步时节流调, 兜底直送待生效绑定后到账)
  int _memberEmailFlushAt = 0;
  Future<void> flushMemberEmail({bool force = false}) async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - _memberEmailFlushAt < 10 * 60 * 1000) return;
    _memberEmailFlushAt = now;
    try {
      await sb.functions.invoke('member-email');
    } catch (_) {}
  }

  Future<String?> registerMyCode() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录，配对码才能登记';
    try {
      await sb.rpc('register_pair_code', params: {'p_code': myCode});
      myCodeAt = DateTime.now().millisecondsSinceEpoch;
      save();
      return null;
    } catch (e) {
      return _serverErr(e);
    }
  }

  Future<String> bindWithCodeServer(String code) async {
    final c = code.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(c)) return '配对码是 6 位数字，检查一下';
    if (bound) return '已经绑定过了，不能重复绑定';
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再绑定';
    try {
      await sb.rpc('bind_pair_code', params: {'p_code': c});
    } catch (e) {
      return _serverErr(e);
    }
    // 服务端 bind_pair_code 成功 = 双方已绑定, 不再等 MQTT 消息确认
    update(() {
      coupleCode = c;
      partnerConfirmed = true;
    });
    _startSync();
    publishProfile();
    refreshMyStatus();
    return '绑定成功，你们的小空间开通啦';
  }

  int _assetsSyncAt = 0;
  String assetsSyncState = ''; // 会员页可见的同步状态, 失败不再静默
  // 状态文案没变就不通知: 5 秒轮询在「正在同步/已同步」间来回切是会员页抖动的根因
  void _setAssetsSyncState(String v) {
    if (assetsSyncState == v) return;
    assetsSyncState = v;
    notifyListeners();
  }

  Future<void> syncServerAssets({bool force = false}) async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) {
      _setAssetsSyncState('未登录，登录后自动同步会员');
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!force && nowMs - _assetsSyncAt < 20000) return;
    _assetsSyncAt = nowMs;
    // 已同步过就保留已同步文案静默刷新, 不闪回「正在同步」; 首次/失败后才显示同步中
    if (!assetsSyncState.contains('已同步')) {
      _setAssetsSyncState('正在同步服务端会员…');
    }
    Object? lastErr;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final data = await sb.rpc('get_my_assets')
            .timeout(const Duration(seconds: 12));
        _applyAssets(data);
        _setAssetsSyncState(isMember
            ? '服务端会员已同步 · $memberLabel'
            : '服务端已同步，暂无生效会员');
        flushMemberEmail();
        return;
      } catch (e) {
        lastErr = e;
        if (e.toString().contains('ACCOUNT_BANNED')) break;
        await Future.delayed(Duration(seconds: 2 * (attempt + 1)));
      }
    }
    _assetsSyncAt = 0; // 失败不占节流, 下次进页立刻重试
    _setAssetsSyncState('会员同步失败，点下方按钮重试');
    if (lastErr != null && lastErr.toString().contains('ACCOUNT_BANNED')) {
      accountBanned = true;
      SyncService.I.stop();
      notifyListeners();
      save();
    }
  }

  /// 查服务端绑定状态并同步到本地: 对方已输入配对码绑定时,
  /// 这边不用等 MQTT 消息, 约 1 分钟内(或进绑定页点刷新)自动变已绑定。
  /// SQL 未执行/网络失败时静默跳过, 保留 MQTT 确认兜底。
  int _serverUnboundSeen = 0; // 服务端连续报未绑定次数, 防一次误报误解绑

  /// 服务端已解绑 (对方被封禁/对方解除): 同步本地未绑定状态。
  /// 保留本地记录与积分, 只断双人同步并清对方状态/同意。

  /// 解绑/换对象时清掉旧情侣空间全部本地数据 (消息/报备/日记/愿望/
  /// 100件小事/相册/存钱罐/对方状态与轨迹/同意开关), 防现任看到前任的。
  /// 账号资料、积分、会员保留 (积分清零由主动解绑单独处理)。
  void _clearCoupleSpaceData() {
    for (final ph in album.toList()) {
      deletePhotoBytes(ph.id).catchError((_) {});
    }
    album.clear(); deletedPhotoIds.clear(); _albumScope = '';
    timeline.clear(); timelineKeys.clear(); seenMids.clear();
    unreadChat = 0; partnerReadUpToTs = 0; partnerReadAt = 0;
    diary.clear(); wishes.clear();
    jarGoalName = '一起去旅行'; jarTarget = 5200; jarSaved = 0; jarDays.clear();
    todoDone.clear(); todoDeleted.clear(); todoCustom.clear(); checked.clear();
    partnerCheckins.clear(); partnerTrack.clear();
    // 情侣成就失效: 双人打卡/里程碑/已领情侣任务全清, 成就按真实数据算自动归零;
    // 已看标记只清情侣成就, 抽奖徽章/会员专属(个人资产)保留
    myCheckins.clear(); claimedMilestones.clear(); claimedTasks.clear();
    seenAchievements.removeAll(coupleAchievementIds);
    partnerCoupleTitle = '';
    partnerUsage = {}; partnerCalls = []; geofences.clear();
    deletedGeofenceIds.clear();
    ta = ''; partnerGender = ''; partnerCallMe = ''; partnerAvatarB64 = '';
    partnerBirthday = ''; partnerPhone = ''; partnerOnline = false;
    partnerWifi = ''; partnerNetwork = ''; partnerBattery = null;
    partnerCharging = false; partnerLat = null; partnerLng = null;
    partnerSteps = null; partnerWeather = '';
    partnerMood = ''; partnerMoodDay = '';
    partnerDailyLine = ''; partnerLineDay = ''; meetDay = '';
    startDay = null;
    quizMyQ = ''; quizMyA = ''; quizTaQ = ''; quizTaA = '';
    truthMyQ = ''; truthTaQ = ''; truthTaA = ''; truthMyA = '';
    todayDish = null; myVote = ''; myVoteDay = '';
    partnerVote = ''; partnerVoteDay = '';
    for (final k in consentKeys) { toggles[k] = false; partnerConsent[k] = false; }
    declinedConsent.clear();
    // 同步游标保留不回退: 回退会把服务端旧对象消息重新拉回来
    lastPartnerAt = 0;
  }

  /// 绑定到新情侣码时: 与上一段不同就先清旧空间数据再同步, 防泄漏。
  void _guardNewCoupleCode(String code) {
    if (code.isEmpty) return;
    if (_lastCoupleCode.isNotEmpty && _lastCoupleCode != code) {
      _clearCoupleSpaceData();
    }
    _lastCoupleCode = code;
  }

  void _applyServerUnbind(String reason) {
    SyncService.I.stop();
    _serverUnboundSeen = 0;
    coupleCode = '';
    partnerConfirmed = false;
    // 对方解绑/被封禁: 旧空间数据全清, 不留旧聊天报备在消息页
    _clearCoupleSpaceData();
    timeline.add(ChatItem(
        reason == 'partner_banned'
            ? '对方账号已被封禁，绑定已自动解除'
            : '绑定已解除，你们的小空间已关闭',
        mine: false, time: _hhmm(DateTime.now()), isReport: true));
    notifyListeners();
    save();
    _syncToAccount(); // 覆盖账号 metadata 里的旧情侣码, 防重登复活绑定
  }

  Future<bool> checkBindingStatus() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null || accountBanned) {
      return bound;
    }
    try {
      final data = await sb.rpc('get_my_binding');
      if (data is Map && data['bound'] == false && partnerConfirmed) {
        // 此前只处理 bound=true, 服务端解绑后本地永远显示已绑定
        // (封禁另一方不自动解绑的根因)。partner_banned 立刻同步;
        // 普通未绑定连续两次确认再解, 防网络/竞态误报。
        final reason = '${data['reason'] ?? ''}';
        if (reason == 'partner_banned' || ++_serverUnboundSeen >= 2) {
          _applyServerUnbind(reason);
        }
        return bound;
      }
      if (data is Map && data['bound'] == true) {
        _serverUnboundSeen = 0;
        final code = '${data['code'] ?? ''}'.trim();
        if (code.isNotEmpty && (code != coupleCode || !partnerConfirmed)) {
          _guardNewCoupleCode(code);
          final wasBound = bound;
          coupleCode = code;
          partnerConfirmed = true;
          if (!wasBound) {
            timeline.add(ChatItem('绑定成功，你们的小空间开通啦',
                mine: false, time: _hhmm(DateTime.now()), isReport: true));
          }
          notifyListeners();
          save();
          _syncToAccount();
          _startSync();
          publishProfile();
          SyncService.I.publishStatus();
          refreshMyStatus();
        }
      }
    } catch (_) {
      // get_my_binding 未部署或网络失败: 不误判未绑定, 等下轮/MQTT
    }
    // 情侣码已与服务器一致时也要自愈同步通道(旧版只在变化时启动)
    if (coupleCode.isNotEmpty) {
      _startSync();
      SyncService.I.ensureConnected();
      _startRealtime();
    }
    return bound;
  }

  /// 查账号封禁/申诉状态 (后台封禁或解封后同步到 App; SQL 未执行时静默跳过)
  Future<void> checkAccountStatus() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    try {
      final data = await sb.rpc('get_my_account_status');
      if (data is Map) {
        final was = accountBanned;
        accountBanned = data['banned'] == true;
        banReason = '${data['reason'] ?? ''}';
        bannedAt = '${data['bannedAt'] ?? ''}';
        final appeal = data['appeal'];
        if (appeal is Map) {
          appealStatus = '${appeal['status'] ?? ''}';
          appealReviewNote = '${appeal['reviewNote'] ?? ''}';
        } else {
          appealStatus = '';
          appealReviewNote = '';
        }
        if (accountBanned) {
          SyncService.I.stop();
          // 封禁通知邮件兜底触发: 后台封禁时已触发发送, 万一没发出去,
          // 被封者打开 App 时补触发一次 (服务端只发收件人是本人的待发邮件,
          // QQ 合成邮箱根本不入队)。每次封禁 (bannedAt 变化) 只触发一次。
          if (_banEmailFlushedFor != bannedAt) {
            _banEmailFlushedFor = bannedAt;
            () async {
              try {
                await sb.functions.invoke('ban-email');
              } catch (_) {}
            }();
          }
        }
        if (was != accountBanned || accountBanned) {
          notifyListeners();
          save();
        }
        if (was && !accountBanned) {
          // 刚解封: 立刻恢复双人同步与资产, 不用重登/等定时器
          _startSync();
          SyncService.I.ensureConnected();
          _startRealtime();
          _pollSyncMessages();
          checkBindingStatus();
          syncServerAssets(force: true);
        }
      }
    } catch (_) {}
  }

  /// 提交封禁申诉, 返回给用户看的结果文案
  Future<String> submitBanAppeal(String content, String contact) async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再申诉';
    try {
      await sb.rpc('submit_ban_appeal',
          params: {'p_content': content.trim(), 'p_contact': contact.trim()});
      appealStatus = 'pending';
      appealReviewNote = '';
      notifyListeners();
      save();
      return '申诉已提交，管理员审核后会在这里显示结果';
    } catch (e) {
      final m = e.toString();
      if (m.contains('APPEAL_PENDING')) return '你已经提交过申诉啦，正在审核中';
      if (m.contains('APPEAL_TOO_SOON')) return '上次申诉刚被驳回，补充说明后 1 小时再提交';
      if (m.contains('APPEAL_LIMIT')) return '申诉提交太频繁啦，过几天再试，或发邮件申诉';
      if (m.contains('APPEAL_CONTENT_LENGTH')) return '申诉内容写 5 到 500 字';
      if (m.contains('NOT_BANNED')) return '账号没有被封禁，不用申诉';
      return '申诉没提交成功，检查网络后稍后再试';
    }
  }

  /// 从服务端拉对方打卡 (对方签了但 MQTT 没送到时兜底, 每分钟随资产同步)
  Future<void> syncPartnerCheckins() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    try {
      // 双方签到一起拉: 自己换机/重登后本地为空也不再连续0天
      final data = await sb.rpc('get_couple_checkins');
      if (data is Map) {
        var changed = false;
        if (data['myCheckins'] is List) {
          final before = myCheckins.length;
          myCheckins.addAll(
              (data['myCheckins'] as List).map((e) => e.toString()));
          if (myCheckins.length != before) changed = true;
        }
        if (data['partnerCheckins'] is List) {
          final before = Set<String>.of(partnerCheckins);
          partnerCheckins.addAll(
              (data['partnerCheckins'] as List).map((e) => e.toString()));
          if (partnerCheckins.length != before.length) {
            _notePartnerCheckins(before);
            changed = true;
          }
        }
        if (changed) {
          _settleCheckinRewards();
          notifyListeners();
          save();
          scheduleAchievementCheck();
        }
        return;
      }
    } catch (_) {}
    // 旧服务端兜底: 只拉对方
    if (!bound) return;
    try {
      final data = await sb.rpc('get_partner_checkins');
      if (data is List) {
        final before = Set<String>.of(partnerCheckins);
        partnerCheckins.addAll(data.map((e) => e.toString()));
        if (partnerCheckins.length != before.length) {
          _notePartnerCheckins(before);
          _settleCheckinRewards();
          notifyListeners();
          save();
        }
      }
    } catch (_) {}
  }

  Future<String> checkInServer() async {
    if (checkedToday) return '今天已经签到啦';
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再打卡';
    try {
      final data = await sb.rpc('server_checkin',
          params: {'p_couple_code': syncCode});
      myCheckins.add(todayKey);
      SyncService.I.publishCheckin(todayKey);
      _applyAssets(data);
      notifyListeners();
      save();
      return (data is Map && data['already'] == true)
          ? '今天已经签到啦' : '签到成功，积分已到账';
    } catch (e) {
      return _serverErr(e);
    }
  }

  Future<String> makeupServer() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再补签';
    try {
      final data = await sb.rpc('server_makeup',
          params: {'p_couple_code': syncCode});
      final y = dayKey(DateTime.now().subtract(const Duration(days: 1)));
      myCheckins.add(y);
      SyncService.I.publishCheckin(y);
      _applyAssets(data);
      notifyListeners();
      save();
      return (data is Map && data['already'] == true) ? '昨天已经签过啦' : '补签成功';
    } catch (e) {
      return _serverErr(e);
    }
  }

  Future<String> exchangeServer(String kind) async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再兑换';
    try {
      final idem = 'ex-$kind-${DateTime.now().millisecondsSinceEpoch}';
      final data = await sb.rpc('exchange_item', params: {
        'p_kind': kind, 'p_idem': idem, 'p_couple_code': syncCode,
      });
      _applyAssets(data);
      if (kind == 'month') {
        await syncServerAssets();
        await flushMemberEmail(force: true);
      }
      return kind == 'lottery'
          ? '兑换成功，抽奖次数 +1'
          : kind == 'makeup'
              ? '兑换成功，补签卡 +1'
              : '兑换成功，Aimely Plus 已开通 30 天';
    } catch (e) {
      return _serverErr(e);
    }
  }

  Future<String> claimTaskServer(String id, int reward) async {
    // 情侣任务未绑定不可领取 (服务端 claim_task 同步校验, 防改包刷分);
    // 周五抽奖日与官方任务是个人任务, 不受绑定限制
    const coupleTaskPrefixes = [
      'daily-checkin-', 'daily-vote-', 'weekly-album-', 'weekly-todo-',
      'weekly-streak-', 'weekend-watch-', 'anniversary-',
    ];
    if (!bound && coupleTaskPrefixes.any(id.startsWith)) {
      return '绑定另一半后才能领取情侣任务';
    }
    if (claimedTasks.contains(id)) return '已经领取啦';
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再领取';
    try {
      final data = await sb.rpc('claim_task',
          params: {'p_task': id, 'p_reward': reward});
      claimedTasks.add(id);
      _applyAssets(data);
      notifyListeners();
      save();
      // 服务端账本已领过: 不二次发分, 如实提示
      if (data is Map && data['already'] == true) return '已经领取啦';
      final got = (data is Map && data['reward'] is num)
          ? (data['reward'] as num).toInt() : reward;
      return '领取成功 +$got 积分';
    } catch (e) {
      return _serverErr(e);
    }
  }

  DateTime? _versionReportedAt;
  /// 上报当前 App 版本+build(后台统计未更新人数用); 每启动一次, 之后6小时节流
  Future<void> reportAppVersion() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    final now = DateTime.now();
    if (_versionReportedAt != null &&
        now.difference(_versionReportedAt!) < const Duration(hours: 6)) return;
    try {
      await sb.rpc('report_app_version',
          params: {'p_version': appVersion, 'p_build': appBuild});
      _versionReportedAt = now;
    } catch (_) {}
  }

  Future<void> syncProfileServer() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    try {
      final data = await sb.rpc('sync_profile', params: {
        'p_nickname': me, 'p_gender': myGender, 'p_birthday': myBirthday,
        'p_city': myCity, 'p_signature': mySignature});
      if (data is Map) {
        inviteCode = '${data['inviteCode'] ?? inviteCode}';
        if (data['invitedBy'] != null) inviteRedeemed = true;
        notifyListeners(); save();
      }
    } catch (_) {}
  }
  Future<String> redeemInvite(String code) async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return '先登录再填邀请码';
    try {
      await syncProfileServer();
      await sb.rpc('redeem_invite', params: {'p_code': code.trim().toUpperCase()});
      inviteRedeemed = true; notifyListeners(); save();
      await syncServerAssets();
      return '邀请码已生效，你 +20 积分，邀请你的好友 +50 积分';
    } catch (e) {
      final m = e.toString();
      if (m.contains('ALREADY_INVITED')) return '你已经填过邀请码啦';
      if (m.contains('INVITE_NOT_FOUND')) return '邀请码不存在，检查一下';
      if (m.contains('INVITE_IS_MINE')) return '不能填自己的邀请码';
      return '邀请码没生效，稍后再试';
    }
  }
  Future<void> fetchOfficial() async {
    final sb = _sb; if (sb == null) return;
    try {
      final data = await sb.rpc('get_official');
      if (data is Map) {
        announcements = ((data['announcements'] as List?) ?? []).whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
        officialTasks = ((data['tasks'] as List?) ?? []).whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
        notifyListeners(); return;
      }
    } catch (_) {}
    try {
      final a = await sb.from('announcements').select().order('pinned', ascending: false).order('created_at', ascending: false).limit(5);
      announcements = (a as List).whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
      final t = await sb.from('official_tasks').select().order('created_at', ascending: false).limit(10);
      officialTasks = (t as List).whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
      notifyListeners();
    } catch (_) {}
  }
  // 后台还没发内容时活动中心也不空着; 后台一发就以后台为准
  List<Map<String,dynamic>> get showAnnouncements {
    final seen = <String>{};
    final deduped = [for (final a in announcements)
      if (seen.add('${a['title']}|${a['body']}')) a];
    return deduped.isNotEmpty ? deduped : [
    {'pinned': true, 'title': '欢迎来到 Aimely', 'body': '基础功能免费，365天双人打卡攒520积分，积分能兑换 Aimely Plus。有问题加官方QQ群 1109731425。'},
    ];
  }
  List<Map<String,dynamic>> get showOfficialTasks {
    final seen = <String>{};
    final deduped = [for (final t in officialTasks)
      if (seen.add('${t['id']}|${t['title']}')) t];
    return deduped.isNotEmpty ? deduped : [
    {'id': 'official-welcome', 'title': '完善个人资料', 'descr': '在账号与登录填昵称、生日、城市后领取', 'points': 20},
    {'id': 'official-douyin', 'title': '发抖音晒 Aimely', 'descr': '发抖音必须@并关注Aimely官方账号，保留24小时，播放量达档送会员，最高永久，点去参与看档位', 'points': 0},
    ];
  }

  /// 服务端抽奖: 返回奖品下标, -1 失败(原因放 lastServerMsg)
  String lastServerMsg = '';
  Future<int> lotteryServer() async {
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) {
      lastServerMsg = '先登录再抽奖';
      return -1;
    }
    try {
      final idem = 'lot-${DateTime.now().millisecondsSinceEpoch}';
      final data = await sb.rpc('lottery_draw',
          params: {'p_idem': idem, 'p_couple_code': syncCode});
      _applyAssets(data);
      await syncServerAssets();
      await flushMemberEmail(force: true);
      if (data is Map && data['prize'] is num) {
        return (data['prize'] as num).toInt();
      }
      lastServerMsg = '抽奖失败，稍后再试';
      return -1;
    } catch (e) {
      lastServerMsg = _serverErr(e);
      return -1;
    }
  }

  void regenerateMyCode() {
    if (pendingBind && coupleCode == myCode) {
      SyncService.I.stop();
      update(() {
        coupleCode = '';
        partnerConfirmed = false;
        myCode = _randomCode();
        myCodeAt = DateTime.now().millisecondsSinceEpoch;
      });
    } else {
      update(() {
        myCode = _randomCode();
        myCodeAt = DateTime.now().millisecondsSinceEpoch;
      });
    }
  }

  /// 取消等待绑定确认
  void cancelPendingBind() {
    SyncService.I.stop();
    update(() {
      coupleCode = '';
      partnerConfirmed = false;
      partnerOnline = false;
    });
  }

  /// 我生成码发给 Ta: 只是进入等待确认, 对方输入码并打开 App 后
  /// 在频道里出现, _onPartner 收到对方消息才算绑定成功。
  void bindWithMyCode() {
    update(() {
      coupleCode = myCode;
      partnerConfirmed = false;
    });
    _startSync();
    refreshMyStatus();
  }

  /// 输入 Ta 发来的 6 位配对码: 同样等对方在频道里回应才算绑定成功,
  /// 输错码/对方没打开 App 时只显示等待确认, 不假装已绑定。
  bool bindWithCode(String code) {
    final c = code.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(c)) return false;
    update(() {
      coupleCode = c;
      partnerConfirmed = false;
    });
    _startSync();
    publishProfile();
    refreshMyStatus();
    return true;
  }

  void unbind() {
    SyncService.I.stop();
    update(() {
      coupleCode = '';
      partnerConfirmed = false;
      // 解绑全清旧空间数据 (含相册/日记/100件小事), 防再绑定时泄漏给现任
      _clearCoupleSpaceData();
      // 解除绑定后积分清空
      points = 0;
    });
  }

  /// 消息时间: 今天只显时分, 跨天显月日+时分, 跨年带年份
  static String msgTimeLabel(ChatItem e) {
    final t = e.ts > 0
        ? DateTime.fromMillisecondsSinceEpoch(e.ts)
        : null;
    if (t == null) return e.time;
    final now = DateTime.now();
    final hm = _hhmm(t);
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return hm;
    }
    if (t.year == now.year) return '${t.month}月${t.day}日 $hm';
    return '${t.year}年${t.month}月${t.day}日 $hm';
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// 真聊天: 本地显示 + 经情侣码频道发给对方, 没有自动回复
  void sendChat(String text) {
    final t = text.trim();
    if (t.isEmpty || !bound) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final mid = 'chat-$ts-${timeline.length}';
    timeline.add(ChatItem(t, mine: true, time: _hhmm(DateTime.now()), mid: mid, ts: ts));
    notifyListeners();
    save();
    SyncService.I.publishChat(t, mid: mid, ts: ts);
  }

  /// 身份/称呼变更后经情侣码同步给对方
  void publishProfile() {
    if (coupleCode.isEmpty) return;
    SyncService.I.me = displayMe;
    SyncService.I.publishProfile(myGender, myCall, taCall);
  }

  /// Supabase 实时广播备用通道: MQTT 节点都被挡时, 聊天/在线/定位
  /// 经 supabase.co 转发(与登录记账同一域名, 国内可达)。无需建表。
  void _startRealtime() {
    final sb = _sb;
    if (sb == null || coupleCode.isEmpty) return;
    // 已连通才跳过; 通道死了(订阅失败/被关)要重建,
    // 旧版只要建过就永远 return, 备用通道一死再也活不过来
    if (_rtChannel != null && _rtCode == coupleCode && rtConnected) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_rtChannel != null && _rtCode == coupleCode &&
        nowMs - _rtLastTryMs < 30000) {
      return; // 刚试过, 30 秒后再重建, 防疯狂重连
    }
    _rtLastTryMs = nowMs;
    final old = _rtChannel;
    if (old != null) {
      try { sb.removeChannel(old); } catch (_) {}
    }
    _rtCode = coupleCode;
    rtConnected = false;
    final ch = sb.channel('xfk-couple-$coupleCode',
        opts: const RealtimeChannelConfig(self: false));
    _rtChannel = ch;
    ch.onBroadcast(
      event: 'sync',
      callback: (payload) {
        if (_rtCode != coupleCode || coupleCode.isEmpty) return;
        var m = payload;
        if (m['payload'] is Map) {
          m = Map<String, dynamic>.from(m['payload'] as Map);
        }
        if (m['type'] == null) return;
        SyncService.I.handleIncoming(Map<String, dynamic>.from(m));
      },
    ).subscribe((status, error) {
      rtConnected = status == RealtimeSubscribeStatus.subscribed;
      if (rtConnected) {
        SyncService.I.publish({'type': 'hello'});
        SyncService.I.publishStatus();
      }
      notifyListeners();
    });
  }

  void _markBannedFromServer() {
    if (accountBanned) return;
    accountBanned = true;
    SyncService.I.stop();
    notifyListeners();
    save();
    checkAccountStatus(); // 补封禁原因/时间显示在封禁页
  }

  void _broadcastSync(Map<String, dynamic> msg) {
    if (accountBanned) return; // 封禁中不发任何同步消息
    // 数据库通道 (主通道): 走登录同一域名 HTTPS 入库, 对方轮询拉取。
    // MQTT/Realtime 在部分手机网络连不上时, 这条保证消息/状态/定位互通。
    _sendDbSync(msg);
    if (!rtConnected) _startRealtime();
    final ch = _rtChannel;
    if (ch == null || _rtCode != coupleCode || coupleCode.isEmpty) return;
    try {
      if (jsonEncode(msg).length > 100000) return; // 大图只走 MQTT/数据库
      ch.sendBroadcastMessage(event: 'sync', payload: msg);
    } catch (_) {}
  }

  void _sendDbSync(Map<String, dynamic> msg) {
    if (accountBanned) return;
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    final type = msg['type'] as String? ?? '';
    if (type.isEmpty) return; // ack 也走数据库, 发送方才停重试
    final mid = msg['mid'] as String? ?? '';
    if (mid.isEmpty) return;
    if (jsonEncode(msg).length > (type == 'screen_shot' ? 1800000 : 400000)) return;
    () async {
      try {
        await sb.rpc('send_couple_message', params: {
          'p_mid': mid,
          'p_type': type,
          'p_payload': msg,
        });
      } catch (e) {
        if (e.toString().contains('ACCOUNT_BANNED')) _markBannedFromServer();
        // SQL 未部署/网络失败静默, MQTT/Realtime 仍兜底; 状态类下轮心跳重发
      }
    }();
  }

  /// 数据库通道拉取: 每 5 秒拉对方发来的新消息 (聊天/状态/定位/电量/
  /// WiFi/轨迹/同意状态全在里面), 按 mid 与其它通道去重。
  Future<void> _pollSyncMessages() async {
    if (accountBanned) return;
    final sb = _sb;
    if (sb == null || sb.auth.currentUser == null) return;
    if (coupleCode.isEmpty || _syncPolling) return;
    _syncPolling = true;
    try {
      // 一次拉完所有页: 旧版每 5 秒只拉 100 条, 状态/报备多时
      // 聊天排在后面要等好几轮, 看起来像发不过去
      for (var page = 0; page < 5; page++) {
      final data = await sb.rpc('fetch_couple_messages',
          params: {'p_after_id': _syncCursor});
      if (data is! Map) return;
      final wasDbOk = dbSyncOk;
      dbSyncOk = true;
      final msgs = data['messages'];
      var maxId = _syncCursor;
      if (msgs is List) {
        // 首次拉取: 状态类全处理; 事件类只处理近 7 天的(聊天/报备),
        // 更旧的不重放刷屏。旧版事件类全跳过却推进游标, 对方离线/
        // 升级期间发的聊天被永久吞掉 (v1.5.25 实测)。
        const stateTypes = {
          'status', 'hello', 'consent_state', 'checkin_state', 'profile',
          'avatar', 'todo_state', 'wish_state', 'member', 'album_ids',
          'food_vote', 'mood', 'meet', 'jar', 'quiz', 'truth', 'truth_answer',
          'usage_stats', 'call_log', 'geofence_state', 'device_state', 'watch_state',
        };
        for (final e in msgs) {
          if (e is! Map) continue;
          final id = (e['id'] as num?)?.toInt() ?? 0;
          if (id > maxId) maxId = id;
          final payload = e['payload'];
          if (payload is! Map) continue;
          final m = Map<String, dynamic>.from(payload);
          if (!_syncCursorInit && !stateTypes.contains(m['type'])) {
            final ts = (m['ts'] as num?)?.toInt() ?? 0;
            final ageMs = DateTime.now().millisecondsSinceEpoch - ts;
            if (ts <= 0 || ageMs > 7 * 24 * 3600 * 1000) continue;
          }
          SyncService.I.handleIncoming(m);
        }
      }
      final serverMax = (data['maxId'] as num?)?.toInt() ?? maxId;
      if (serverMax > maxId) maxId = serverMax;
      if (maxId != _syncCursor || !_syncCursorInit) {
        _syncCursor = maxId;
        // 还有下一页时保持首次模式, 旧事件不重放
        if (msgs is! List || msgs.length < 100) _syncCursorInit = true;
        save();
      }
      // 性能修复: 以前每5秒轮询无条件 notify, 整页(含长列表)重建,
      // 滚动正好撞上就一帧一帧卡。没新消息且连接状态没变就不通知。
      if ((msgs is List && msgs.isNotEmpty) || !wasDbOk) {
        notifyListeners();
      }
      if (msgs is! List || msgs.length < 100) break;
      }
    } catch (e) {
      dbSyncOk = false;
      if (e.toString().contains('ACCOUNT_BANNED')) _markBannedFromServer();
    } finally {
      _syncPolling = false;
    }
  }

  void _startSync() {
    if (coupleCode.isEmpty) return;
    _loadAlbum();
    _startBatteryWatch();
    // 网络切换立刻重新采集上报: WiFi 切移动网络对方马上看到, 不等每分钟定时
    _connSub ??= Connectivity().onConnectivityChanged.listen((_) {
      refreshMyStatus();
    });
    SyncService.I.onPublish = _broadcastSync;
    SyncService.I.statusProvider = () => {
          'gender': myGender,
          'callName': myCall,
          'taCall': taCall,
          // 双方同意才同步: 自动报备管 WiFi/电量, 定位共享管位置
          'wifi': consentEffective('自动报备') ? myWifi : '',
          'network': consentEffective('自动报备') ? myNetwork : '',
          'battery': consentEffective('自动报备') ? _myBattery : null,
          'charging': consentEffective('自动报备') && _myCharging,
          'locAlways': consentEffective('定位共享') && myLocationAlways,
          'lat': consentEffective('定位共享') ? myLat : null,
          'lng': consentEffective('定位共享') ? myLng : null,
          'steps': consentEffective('自动报备') ? mySteps : null,
          'weather': consentEffective('自动报备') ? myWeather : '',
          'track': consentEffective('定位共享')
              ? myTrack.take(200).toList()
              : const [],
          'consent': {
            for (final k in consentKeys) k: toggles[k] ?? false
          },
          // 打卡随心跳同步: 对方签了这边最迟30秒看到 (旧版只靠一次性消息, 丢了永远未签)
          'checkins': myCheckins.toList(),
          'birthday': myBirthday,
          'startDay': startDay?.toIso8601String() ?? '',
          // 心情/今日一句话/默契真心话随心跳反复同步: 一次性消息丢了
          // 对方最迟下轮心跳补齐, 不再发了对方永远没收到
          'mood': myMoodDay == todayKey ? myMood : '',
          'moodDay': myMoodDay == todayKey ? myMoodDay : '',
          'line': dailyLineDay == todayKey ? dailyLine : '',
          'lineDay': dailyLineDay == todayKey ? dailyLineDay : '',
          'quizQ': quizMyQ, 'quizA': quizMyA,
          'truthQ': truthMyQ, 'truthAnswerQ': truthTaQ,
          'truthAnswer': truthMyA,
          'device': consentEffective('手机状态') ? myDeviceState : const {},
          'coupleTitle': '', // 成就不再佩戴同步
        };
    SyncService.I.onConn = (ok) {
      syncConnected = ok;
      notifyListeners();
    };
    SyncService.I.checkinProvider = () => myCheckins.toList();
    SyncService.I.onPartner = _onPartner;
    SyncService.I.start(coupleCode, displayMe);
    _startRealtime();
    // 数据库通道轮询 (主通道): 打开 App 立刻拉, 之后每 5 秒拉
    _pollSyncMessages();
    _syncPollTimer ??=
        Timer.periodic(const Duration(seconds: 5), (_) {
      if (coupleCode.isNotEmpty) _pollSyncMessages();
    });
    syncConsentServer();
    if (myCheckins.isNotEmpty) {
      SyncService.I.publishCheckinState(myCheckins.toList());
    }
  }

  int? _myBattery;
  bool _myCharging = false;
  StreamSubscription<BatteryState>? _batterySub;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _batteryTimer;
  int _lastPartnerStatusTs = 0; // 状态时间戳守卫: 旧状态不许覆盖新电量

  /// 电量专项刷新: 充电状态变化立刻上报 + 每30秒轻量采集。
  /// 旧版只靠每分钟全量采集(还含定位10秒超时), 后台定时器停摆时
  /// 充电从79%涨到100%对方一直看旧值。
  void _startBatteryWatch() {
    _batterySub ??= Battery().onBatteryStateChanged.listen((_) async {
      await _refreshBatteryOnly();
    });
    _batteryTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (coupleCode.isNotEmpty) _refreshBatteryOnly();
    });
  }

  Future<void> _refreshBatteryOnly() async {
    try {
      final b = Battery();
      final level = await b.batteryLevel;
      final bs = await b.batteryState;
      final charging =
          bs == BatteryState.charging || bs == BatteryState.full;
      final changed = level != _myBattery || charging != _myCharging;
      _myBattery = level;
      _myCharging = charging;
      if (changed && coupleCode.isNotEmpty) {
        SyncService.I.publishStatus();
        notifyListeners();
      }
    } catch (_) {}
  }

  /// 心情/今日一句话: 只认今天的, 空值不许清掉对方已同步的
  bool _applyMoodLine(Map<String, dynamic> m, [String displayName = '']) {
    var changed = false;
    final who = displayName.isEmpty ? displayTa : displayName;
    final mood = m['mood'] as String? ?? '';
    final moodDay = m['moodDay'] as String? ?? '';
    if (mood.isNotEmpty && (moodDay.isEmpty || moodDay == todayKey)) {
      if (partnerMood != mood || partnerMoodDay != todayKey) {
        partnerMood = mood; partnerMoodDay = todayKey; changed = true;
      }
      // 心情进消息: 事件丢了靠心跳补齐时也要在消息页看得到
      if (addTimelineOnce('rmood|$todayKey|$mood', '$who 今天心情：$mood')) {
        changed = true;
      }
    }
    final line = m['line'] as String? ?? '';
    final lineDay = m['lineDay'] as String? ?? '';
    if (line.isNotEmpty && (lineDay.isEmpty || lineDay == todayKey)) {
      if (partnerDailyLine != line || partnerLineDay != todayKey) {
        partnerDailyLine = line; partnerLineDay = todayKey; changed = true;
      }
      if (addTimelineOnce('rline|$todayKey|$line', '$who 今日一句话：$line')) {
        changed = true;
      }
    }
    if (changed) save();
    return changed;
  }

  /// 默契/真心话状态(心跳携带): 对方答案/提问/回答补齐
  void _applyGameState(Map<String, dynamic> m, [String displayName = '']) {
    var changed = false;
    final who = displayName.isEmpty ? displayTa : displayName;
    final qq = m['quizQ'] as String? ?? '';
    final qa = m['quizA'] as String? ?? '';
    if (qq.isNotEmpty && qa.isNotEmpty) {
      if (quizTaQ != qq || quizTaA != qa) {
        quizTaQ = qq; quizTaA = qa; changed = true;
      }
      if (addTimelineOnce(
          'rquiz|$qq|$qa', '$who 回答了默契问答「$qq」：$qa')) {
        changed = true;
      }
    }
    final tq = m['truthQ'] as String? ?? '';
    if (tq.isNotEmpty) {
      if (truthTaQ != tq) {
        truthTaQ = tq; truthMyA = ''; changed = true;
      }
      if (addTimelineOnce('rtruth|$tq', '$who 发来真心话：$tq')) {
        changed = true;
      }
    }
    final taq = m['truthAnswerQ'] as String? ?? '';
    final taa = m['truthAnswer'] as String? ?? '';
    if (taq.isNotEmpty && taa.isNotEmpty) {
      if (truthMyQ != taq || truthTaA != taa) {
        truthMyQ = taq; truthTaA = taa; changed = true;
      }
      if (addTimelineOnce(
          'rtans|$taq|$taa', '$who 回答真心话「$taq」：$taa')) {
        changed = true;
      }
    }
    if (changed) save();
  }

  void _onPartner(Map<String, dynamic> m) {
    partnerOnline = true;
    lastPartnerAt = DateTime.now().millisecondsSinceEpoch;
    // 对方真的在频道里出现 = 输入了配对码并打开了 App, 这才算绑定成功。
    // member 是服务端 retain 同步, 不算对方确认。
    if (!partnerConfirmed && coupleCode.isNotEmpty &&
        m['type'] != 'member') {
      _guardNewCoupleCode(coupleCode);
      partnerConfirmed = true;
      final n = (m['name'] as String?)?.trim() ?? '';
      timeline.add(ChatItem(
          '绑定成功${n.isNotEmpty ? '，你和 $n' : ''}的小空间开通啦',
          mine: false, time: _hhmm(DateTime.now()), isReport: true));
      save();
    }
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
    if (m['type'] == 'hello') {
      // 对方上线: 回头像、相册清单、100件小事状态, 让对方补齐
      publishAvatar();
      _publishAlbumIds();
      publishTodoState();
      publishVote();
      publishConsentState();
    }
    switch (m['type']) {
      case 'status':
      case 'hello':
        // 三通道竞速: 旧状态(MQTT保留/数据库旧行)晚到不许覆盖新电量
        final sts = (m['ts'] as num?)?.toInt() ?? 0;
        if (sts > 0 && sts < _lastPartnerStatusTs) break;
        if (sts > _lastPartnerStatusTs) _lastPartnerStatusTs = sts;
        partnerStatusAt = sts > 0 ? sts : DateTime.now().millisecondsSinceEpoch;
        _onConsentMap(m['consent']);
        if (m['checkins'] is List) {
          final before = Set<String>.of(partnerCheckins);
          partnerCheckins.addAll(
              (m['checkins'] as List).map((e) => e.toString()));
          if (partnerCheckins.length != before.length) {
            _notePartnerCheckins(before, displayName);
            _settleCheckinRewards();
            save();
          }
        }
        final pb = (m['birthday'] as String? ?? '').trim();
        if (pb.isNotEmpty && pb != partnerBirthday) {
          partnerBirthday = pb;
          save();
        }
        _applyMoodLine(m, displayName);
        _applyGameState(m, displayName);
        if (m['coupleTitle'] is String) partnerCoupleTitle = m['coupleTitle'] as String;
        if (m['device'] is Map) {
          partnerDeviceState = Map<String, dynamic>.from(m['device'] as Map);
        }
        final sdRaw = m['startDay'] as String? ?? '';
        if (sdRaw.isNotEmpty && startDay == null) {
          startDay = DateTime.tryParse(sdRaw);
          if (startDay != null) save();
        }
        // wifi 为空也要清: 对方切到移动网络后旧 WiFi 名不许残留假实时
        if (m.containsKey('wifi')) {
          partnerWifi = (m['wifi'] as String? ?? '').trim();
        }
        if (m['network'] is String) {
          partnerNetwork = m['network'] as String;
          if (partnerNetwork != 'wifi') partnerWifi = '';
        }
        if (m['battery'] is num) partnerBattery = (m['battery'] as num).toInt();
        partnerCharging = m['charging'] == true;
        partnerLocationAlways = m['locAlways'] == true;
        if (m['lat'] is num) partnerLat = (m['lat'] as num).toDouble();
        if (m['lng'] is num) partnerLng = (m['lng'] as num).toDouble();
        if (m['steps'] is num) partnerSteps = (m['steps'] as num).toInt();
        if (m['weather'] is String &&
            (m['weather'] as String).isNotEmpty) {
          partnerWeather = m['weather'] as String;
        }
        if (m['track'] is List) {
          final pts = (m['track'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          if (pts.isNotEmpty) {
            final cutoff = DateTime.now()
                .subtract(const Duration(days: 7))
                .millisecondsSinceEpoch;
            partnerTrack.removeWhere((e) =>
                (e['ts'] as num? ?? 0) < cutoff ||
                pts.any((q) => q['ts'] == e['ts']));
            partnerTrack.addAll(pts);
            save();
          }
        }
        break;
      case 'profile':
        break; // 身份/称呼已在上面解析
      case 'report':
        final t = m['text'] as String? ?? '';
        // 报备持久去重: 旧版无去重, 回退重拉/多通道把同一条
        // 打开/WiFi 报备在时间线刷四五遍
        if (t.isNotEmpty) {
          final rmid = m['mid'] as String? ?? '';
          final rts = (m['ts'] as num?)?.toInt() ?? 0;
          final rtime = _hhmm(rts > 0
              ? DateTime.fromMillisecondsSinceEpoch(rts)
              : DateTime.now());
          // 以时间线本身去重, seenMids 记过但没显示的报备也要补
          final dup = timeline.any((e) =>
              e.isReport && !e.mine &&
              ((rmid.isNotEmpty && e.mid == rmid) ||
               (e.mid.isEmpty && e.text == t && e.time == rtime)));
          if (!dup) {
            _seenMid(rmid);
            timeline.add(ChatItem(t,
                mine: false, time: rtime, isReport: true, mid: rmid,
                ts: rts > 0 ? rts : DateTime.now().millisecondsSinceEpoch));
            save();
            try { _notifyIfBackground(t); } catch (_) {}
          }
        }
        break;
      case 'chat':
        final t = m['text'] as String? ?? '';
        final cmid = m['mid'] as String? ?? '';
        final cts = (m['ts'] as num?)?.toInt() ?? 0;
        final ctime = _hhmm(cts > 0
            ? DateTime.fromMillisecondsSinceEpoch(cts)
            : DateTime.now());
        // 以时间线本身为准去重: seenMids 记过但时间线没落盘时
        // 旧版永久吞掉这条聊天; 现在没显示就补显示
        final shown = timeline.any((e) =>
            !e.mine && !e.isReport &&
            ((cmid.isNotEmpty && e.mid == cmid) ||
             (e.mid.isEmpty && e.text == t && e.time == ctime)));
        if (t.isNotEmpty && !shown) {
          _seenMid(cmid);
          timeline.add(ChatItem(t, mine: false, time: ctime, mid: cmid, ts: cts));
          if (shellTab == 1) sendReadReceipt();
          save();
          try { _notifyChat(t); } catch (_) {}
        }
        break;
      case 'checkin':
        _seenMid(m['mid'] as String? ?? '');
        final d = m['date'] as String? ?? '';
        if (d.isNotEmpty) {
          final before = Set<String>.of(partnerCheckins);
          partnerCheckins.add(d);
          final msg = _settleCheckinRewards();
          // 以日期去重进消息: 已记签到但消息没落盘时也能补显示+通知
          final text = msg ?? '$displayName 已签到打卡';
          if (addTimelineOnce('rcheckin|$d', text)) {
            _notifyIfBackground('$displayName 已签到打卡');
          } else if (!before.contains(d)) {
            _notifyIfBackground('$displayName 已签到打卡');
          }
          save();
        }
        break;
      case 'checkin_state':
        final ds = (m['dates'] as List?)?.map((e) => e.toString()) ?? [];
        final beforeDs = Set<String>.of(partnerCheckins);
        partnerCheckins.addAll(ds);
        _notePartnerCheckins(beforeDs, displayName);
        _settleCheckinRewards();
        save();
        break;
      case 'diary':
        final de = m['entry'];
        if (de is Map && !diary.any((e) => e['id'] == de['id'])) {
          _notifyIfBackground('$displayName 写了一篇情侣日记');
          diary.add(Map<String, dynamic>.from(de));
          timeline.add(ChatItem('$displayName 写了一篇情侣日记',
              mine: false, time: _hhmm(DateTime.now()), isReport: true));
          save();
        }
        break;
      case 'wish':
        final ww = m['wish'];
        if (ww is Map && !wishes.any((e) => e['id'] == ww['id'])) {
          wishes.add(Map<String, dynamic>.from(ww));
          save();
        }
        break;
      case 'wish_state':
        final ws = m['wishes'];
        if (ws is List) {
          wishes
            ..clear()
            ..addAll(ws.whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e)));
          save();
        }
        break;
      case 'reconcile':
        _notifyIfBackground('$displayName 想和你和好，先抱抱');
        timeline.add(ChatItem('$displayName 想和你和好，先抱抱',
            mine: false, time: _hhmm(DateTime.now()), isReport: true));
        save();
        break;
      case 'quiz':
        final nq = m['q'] as String? ?? '';
        final na = m['answer'] as String? ?? '';
        if (nq.isNotEmpty && na.isNotEmpty) {
          quizTaQ = nq; quizTaA = na;
          addTimelineOnce('rquiz|$nq|$na', '$displayName 回答了默契问答「$nq」：$na');
          save();
        }
        break;
      case 'truth':
        final tq2 = m['q'] as String? ?? '';
        if (tq2.isNotEmpty) {
          if (truthTaQ != tq2) {
            _notifyIfBackground('$displayName 发来真心话');
            truthTaQ = tq2; truthMyA = '';
          }
          addTimelineOnce('rtruth|$tq2', '$displayName 发来真心话：$tq2');
          save();
        }
        break;
      case 'truth_answer':
        final taq2 = m['q'] as String? ?? truthMyQ;
        final taa2 = m['answer'] as String? ?? '';
        if (taa2.isNotEmpty) {
          truthMyQ = taq2; truthTaA = taa2;
          addTimelineOnce('rtans|$taq2|$taa2', '$displayName 回答真心话「$taq2」：$taa2');
          save();
        }
        break;
      case 'mood':
        _applyMoodLine(m, displayName);
        break;
      case 'meet':
        meetDay = m['day'] as String? ?? meetDay; save(); break;
      case 'jar':
        if (m['saved'] is num) jarSaved = (m['saved'] as num).toInt();
        if (m['target'] is num) jarTarget = (m['target'] as num).toInt();
        if (m['goal'] is String) jarGoalName = m['goal'] as String;
        if (m['days'] is List) {
          jarDays.addAll((m['days'] as List).map((e) => e.toString()));
        }
        save();
        break;
      case 'member':
        // 小程序收款成功后经情侣码 MQTT 同步（retain，离线重连也能收到）
        final plan = m['plan'] as String? ?? '';
        final until = DateTime.tryParse(m['memberUntil'] as String? ?? '');
        if (plan.isNotEmpty && until != null && until.isAfter(DateTime.now())) {
          memberPlan = plan;
          memberUntil = until;
          timeline.add(ChatItem('Aimely Plus 开通成功 · $memberLabel',
              mine: false, time: _hhmm(DateTime.now()), isReport: true));
          save();
        }
        break;
      case 'avatar':
        final d = m['data'] as String? ?? '';
        if (d.isNotEmpty && d != partnerAvatarB64) {
          partnerAvatarB64 = d;
          save();
        }
        break;
      case 'photo':
        final pj = m['photo'];
        if (pj is Map<String, dynamic>) _onAlbumPhoto(pj);
        break;
      case 'photo_delete':
        final pid = m['id'] as String? ?? '';
        if (pid.isNotEmpty) {
          album.removeWhere((e) => e.id == pid);
          deletedPhotoIds.add(pid);
          deletePhotoBytes(pid);
          _saveAlbum();
        }
        break;
      case 'album_ids':
        final ids = (m['ids'] as List? ?? []).map((e) => e.toString());
        final want = ids
            .where((id) =>
                !deletedPhotoIds.contains(id) &&
                !album.any((e) => e.id == id))
            .toList();
        if (want.isNotEmpty) {
          SyncService.I.publish({'type': 'album_want', 'ids': want});
        }
        break;
      case 'album_want':
        final wantIds =
            (m['ids'] as List? ?? []).map((e) => e.toString()).toSet();
        for (final photo in album.where((e) => e.mine && wantIds.contains(e.id))) {
          SyncService.I.publish({'type': 'photo', 'photo': photo.toJson()});
        }
        break;
      case 'consent_state':
        _onConsentMap(m['consent']);
        break;
      case 'consent_request':
        final key = m['key'] as String? ?? '';
        if (consentKeys.contains(key) &&
            !_seenMid(m['mid'] as String? ?? '')) {
          partnerConsent[key] = true;
          if (toggles[key] ?? false) {
            publishConsentState();
          } else if (!_consentServerSynced || !_uiSeenLoaded) {
            // 刚重登本地开关还没从服务端恢复: 先同步, 同步后统一判待弹,
            // 避免已同意的权限被保留消息重复弹
            syncConsentServer();
          } else {
            declinedConsent.remove(key);
            _notifyIfBackground('$displayName 请求开启「$key」');
            _showConsentRequest(displayName, key);
          }
          save();
        }
        break;
      case 'consent_reply':
        if (_seenMid(m['mid'] as String? ?? '')) break;
        final key = m['key'] as String? ?? '';
        final ctx = navKey.currentContext;
        if (ctx != null && key.isNotEmpty) {
          toast(ctx,
              m['accepted'] == true ? '$displayName 同意了「$key」，已生效' : '$displayName 拒绝了「$key」');
        }
        break;
      case 'food_vote':
        final dish = m['dish'] as String? ?? '';
        final day = m['day'] as String? ?? '';
        if (dish.isNotEmpty && day == todayKey) {
          partnerVote = dish;
          partnerVoteDay = day;
          save();
        }
        break;
      case 'device_event':
        final t = m['text'] as String? ?? '';
        if (t.isNotEmpty) {
          addTimelineOnce('dev|${m['mid']}', t,
              ts: (m['ts'] as num?)?.toInt() ?? 0);
          _notifyIfBackground(t);
        }
        break;
      case 'app_open':
        // 对方打开了什么App进消息报备; 10分钟内连续切应用合并成一条
        // 更新同一条(防刷屏), 不逐个刷。按消息mid去重, 三通道只算一次。
        final appName = (m['app'] as String? ?? '').trim();
        final ats = (m['at'] as num?)?.toInt() ?? 0;
        final amid = 'appopenmsg|${m['mid']}';
        if (appName.isNotEmpty && !timelineKeys.contains(amid)) {
          timelineKeys.add(amid);
          final at = ats > 0 ? ats : DateTime.now().millisecondsSinceEpoch;
          final idx = timeline.lastIndexWhere((e) =>
              e.isReport && e.mid.startsWith('appopen|') &&
              at - e.ts >= 0 && at - e.ts < 10 * 60 * 1000);
          if (idx >= 0) {
            final old = timeline[idx];
            // 旧文案「X 打开了微信」或「X 打开了微信、抖音（已合并2个应用）」
            final base = old.text.split('（已合并').first;
            final apps = base.contains(' 打开了')
                ? base.split(' 打开了').last.split('、')
                : <String>[];
            if (!apps.contains(appName)) apps.add(appName);
            timeline[idx] = ChatItem(
                '$displayName 打开了${apps.join('、')}'
                '${apps.length > 1 ? '（已合并${apps.length}个应用）' : ''}',
                mine: false,
                time: _hhmm(DateTime.fromMillisecondsSinceEpoch(at)),
                isReport: true, mid: old.mid, ts: at);
          } else {
            timeline.add(ChatItem('$displayName 打开了$appName',
                mine: false,
                time: _hhmm(DateTime.fromMillisecondsSinceEpoch(at)),
                isReport: true, mid: 'appopen|$at', ts: at));
            if (shellTab != 1) unreadChat++;
          }
          _notifyIfBackground('$displayName 打开了$appName');
          save();
        }
        break;
      case 'usage_stats':
        if (m['usage'] is Map) {
          partnerUsage = Map<String, dynamic>.from(m['usage'] as Map);
          save();
        }
        break;
      case 'call_log':
        if (m['calls'] is List) {
          partnerCalls = (m['calls'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          save();
        }
        break;
      case 'geofence_state':
        if (m['deleted'] is List) {
          deletedGeofenceIds
              .addAll((m['deleted'] as List).map((e) => e.toString()));
          geofences.removeWhere(
              (g) => deletedGeofenceIds.contains(g['id']?.toString()));
        }
        if (m['places'] is List) {
          // 按 id 合并, 不整表覆盖: 旧版对方旧列表晚到会把刚添加的提醒冲掉
          for (final e in (m['places'] as List).whereType<Map>()) {
            final place = Map<String, dynamic>.from(e);
            final id = place['id']?.toString() ?? '';
            if (id.isEmpty || deletedGeofenceIds.contains(id)) continue;
            final i = geofences.indexWhere((g) => g['id']?.toString() == id);
            if (i >= 0) {
              geofences[i] = place;
            } else {
              geofences.add(place);
            }
          }
          save();
          _checkGeofences(announceInitial: true);
        }
        break;
      case 'geofence_event':
        final t = m['text'] as String? ?? '';
        if (t.isNotEmpty) {
          addTimelineOnce('geo|${m['mid']}', t);
          _notifyIfBackground(t);
        }
        break;
      case 'typing':
        partnerTypingAt = DateTime.now().millisecondsSinceEpoch;
        break;
      case 'read_receipt':
        final upTo = (m['readUpToTs'] as num?)?.toInt() ?? 0;
        if (upTo > partnerReadUpToTs) partnerReadUpToTs = upTo;
        partnerReadAt = (m['readAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        save();
        break;
      case 'bubble_state':
      case 'emoji_bomb':
        break; // 已移除功能: 旧版本消息静默忽略
      case 'command':
        _executeCommand(m, displayName);
        break;
      case 'command_ack':
        _pendingCommands.remove(m['cmdId']?.toString())?.cancel();
        final t = m['text'] as String? ?? '';
        if (t.isNotEmpty) lastCommandStatus = t;
        if (t.isNotEmpty) {
          addTimelineOnce('ack|${m['mid']}', t);
          final ctx = navKey.currentContext;
          if (ctx != null) toast(ctx, t);
        }
        break;
      case 'screen_shot':
        final d = m['data'] as String? ?? '';
        if (d.isNotEmpty) {
          partnerScreenB64 = d;
          addTimelineOnce('shot|${m['mid']}', '$displayName 的实时截屏到了，去远程守护查看');
          _notifyIfBackground('$displayName 的实时截屏到了');
        }
        break;
      case 'todo_state':
        _onTodoState(m);
        break;
      case 'watch_event':
      case 'watch_state':
        final w = m['watch'];
        if (w is Map) {
          SyncService.watchHandler?.call(Map<String, dynamic>.from(w));
        }
        break;
    }
    notifyListeners();
  }

  /// 步数: 本机计步传感器真读(开机累计值减今日基线), 无传感器/未授权则不显示
  void _startPedometer() {
    if (_stepSub != null) return;
    try {
      _stepSub = Pedometer.stepCountStream.listen((e) {
        final total = e.steps;
        if (_stepBaselineDay != todayKey || _stepBaseline < 0 ||
            total < _stepBaseline) {
          _stepBaseline = total;
          _stepBaselineDay = todayKey;
          mySteps = 0;
        } else {
          mySteps = total - _stepBaseline;
        }
        notifyListeners();
        save();
        if (coupleCode.isNotEmpty) SyncService.I.publishStatus();
      }, onError: (_) {
        // 没权限时流会报错, 清掉订阅标记, 授权后能重新订阅
        // (旧版报错后 _stepSub 一直非空, 再授权也读不到步数)
        _stepSub?.cancel();
        _stepSub = null;
      });
    } catch (_) {}
  }

  Future<void> requestStepsPermission() async {
    try {
      await Permission.activityRecognition.request();
    } catch (_) {}
    await _stepSub?.cancel();
    _stepSub = null;
    _startPedometer();
  }

  /// 天气: 按本机位置查 Open-Meteo(免费无 key), 查不到就不显示
  Future<void> _refreshWeather() async {
    if (myLat == null || myLng == null) return;
    try {
      final uri = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=$myLat&longitude=$myLng&current=temperature_2m,weather_code');
      var r = await http.get(uri).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) {
        r = await http.get(uri).timeout(const Duration(seconds: 12));
      }
      if (r.statusCode != 200) return;
      final cur = (jsonDecode(r.body) as Map)['current'] as Map?;
      if (cur == null) return;
      final t = (cur['temperature_2m'] as num?)?.round();
      final code = (cur['weather_code'] as num?)?.toInt() ?? -1;
      const desc = <int, String>{
        0: '晴', 1: '晴间多云', 2: '多云', 3: '阴', 45: '雾', 48: '雾',
        51: '毛毛雨', 53: '毛毛雨', 55: '毛毛雨', 61: '小雨', 63: '中雨',
        65: '大雨', 71: '小雪', 73: '中雪', 75: '大雪', 80: '阵雨',
        81: '阵雨', 82: '暴雨', 95: '雷阵雨',
      };
      if (t != null) myWeather = '${desc[code] ?? '天气'} $t°C';
    } catch (_) {}
  }

  void _recordTrackPoint() {
    if (myLat == null || myLng == null) return;
    final now = DateTime.now();
    final last = myTrack.isEmpty ? null : myTrack.last;
    if (last != null && last['day'] == todayKey) {
      final d = Geolocator.distanceBetween(myLat!, myLng!,
          (last['lat'] as num).toDouble(), (last['lng'] as num).toDouble());
      final mins = now.difference(
          DateTime.fromMillisecondsSinceEpoch(last['ts'] as int)).inMinutes;
      if (d < 80 && mins < 10) return; // 太近太频不记, 防轨迹刷屏
    }
    myTrack.add({
      'lat': myLat, 'lng': myLng,
      'ts': now.millisecondsSinceEpoch, 'day': todayKey,
    });
    myTrack.removeWhere((e) =>
        DateTime.fromMillisecondsSinceEpoch(e['ts'] as int)
            .isBefore(now.subtract(const Duration(days: 7))));
    if (myTrack.length > 500) {
      myTrack.removeRange(0, myTrack.length - 500);
    }
  }

  void _showConsentRequest(String name, String key) {
    if (_consentDialogOpen.contains(key)) return;
    final ctx = navKey.currentContext;
    if (ctx == null) {
      // 导航还没就绪 (刚启动): 稍后重试, 别把请求吞掉
      Future.delayed(const Duration(seconds: 2), () {
        if (bound &&
            (partnerConsent[key] ?? false) &&
            !(toggles[key] ?? false) &&
            !declinedConsent.contains(key)) {
          _showConsentRequest(name, key);
        }
      });
      return;
    }
    _consentDialogOpen.add(key);
    showDialog<bool>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        backgroundColor: Store.I.appBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        title: Row(children: [
          const StickerIcon('shield', size: 44),
          const SizedBox(width: 10),
          Expanded(
            child: Text('$name 请求开启「$key」',
                style: TextStyle(
                    fontWeight: FontWeight.w900, color: ink, height: 1.3)),
          ),
        ]),
        content: Text(
            '对方已同意开启「$key」，你同意后双方才生效。之后任何一方在双人绑定页关掉开关，都会立即失效。',
            style: TextStyle(color: subInk, height: 1.6)),
        actions: [
          CuteButton(
            secondary: true,
            onPressed: () => Navigator.of(dctx).pop(false),
            child: const Text('拒绝'),
          ),
          CuteButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            icon: 'check',
            child: const Text('同意开启'),
          ),
        ],
      ),
    ).then((ok) {
      _consentDialogOpen.remove(key);
      if (ok == true) {
        setConsent(key, true);
        SyncService.I.publishReliable(
            {'type': 'consent_reply', 'key': key, 'accepted': true});
      } else {
        declinedConsent.add(key);
        save();
        SyncService.I.publishReliable(
            {'type': 'consent_reply', 'key': key, 'accepted': false});
      }
    });
  }

  /// 采集本机真实状态: WiFi 名 / 电量 / 位置(已授权时), 同步给对方
  Future<void> refreshMyStatus({bool report = false}) async {
    try {
      // 先判真实连接方式 (只需普通网络状态权限, 不分几G、不加电话权限)
      final results = await Connectivity().checkConnectivity();
      if (results.contains(ConnectivityResult.wifi)) {
        myNetwork = 'wifi';
      } else if (results.contains(ConnectivityResult.mobile)) {
        myNetwork = 'mobile';
      } else if (results.contains(ConnectivityResult.ethernet)) {
        myNetwork = 'ethernet';
      } else if (results.contains(ConnectivityResult.none)) {
        myNetwork = 'none';
      } else if (results.isNotEmpty) {
        myNetwork = 'mobile'; // vpn/其它: 底层多为移动数据, 只说移动网络在线
      }
      if (myNetwork == 'wifi') {
        final wifi = await NetworkInfo().getWifiName();
        final clean = (wifi ?? '').replaceAll('"', '').trim();
        if (clean.isNotEmpty && clean != '<unknown ssid>') {
          if (report && clean != myWifi && clean != _lastWifiReport && consentEffective('自动报备')) {
            _lastWifiReport = clean;
            SyncService.I.publishReport('$displayMe 连接了 WiFi「$clean」');
          }
          myWifi = clean;
        } else {
          myWifi = ''; // 在 WiFi 上但读不到名字, 不拿旧名字冒充
        }
      } else {
        myWifi = ''; // 不是 WiFi 立即清旧名, 对方只看到移动网络在线
      }
    } catch (_) {}
    try {
      final b = Battery();
      _myBattery = await b.batteryLevel;
      final bs = await b.batteryState;
      // 满电时系统报 full 不是 charging, 旧版 100% 还显示未充电
      _myCharging = bs == BatteryState.charging || bs == BatteryState.full;
    } catch (_) {}
    try {
      final perm = await Geolocator.checkPermission();
      myLocationAlways = perm == LocationPermission.always;
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        // 先用上次位置兜底: 室内定位超时旧版直接发空, 对方看不到位置;
        // 有兜底先同步, 当前位置取到再覆盖
        try {
          final last = await Geolocator.getLastKnownPosition();
          if (last != null && myLat == null) {
            myLat = last.latitude;
            myLng = last.longitude;
          }
        } catch (_) {}
        try {
          final pos = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.medium,
                  timeLimit: Duration(seconds: 10)));
          myLat = pos.latitude;
          myLng = pos.longitude;
        } catch (_) {
          // 超时保留上次位置, 不清空
        }
        if (myLat != null && consentEffective('定位共享')) {
          _recordTrackPoint();
        }
        await _refreshWeather();
      }
    } catch (_) {}
    notifyListeners();
    save();
    if (coupleCode.isNotEmpty) SyncService.I.publishStatus();
    _syncDeviceFeatures();
    if (report && consentEffective('自动报备')) {
      // 打开报备 30 分钟内只发一次: 反复开关/升级重开不再刷屏
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - _lastOpenReportAt > 30 * 60 * 1000) {
        _lastOpenReportAt = nowMs;
        SyncService.I.publishReport('$displayMe 打开了 Aimely');
      }
    }
  }


  // ---------- 全跑通: 设备事件/围栏/远程指令/聊天增强 ----------
  Future<void> _syncDeviceFeatures() async {
    myDeviceState = await DeviceBridge.state();
    // 锁屏状态卡: 对方步数/电量/WiFi/位置常驻通知, 锁屏可见
    if (bound) {
      final parts = <String>[
        if (partnerSteps != null) '$partnerSteps 步',
        if (partnerBattery != null) '电量 $partnerBattery%',
        partnerNetworkLabel,
        if (distanceKm != null) '相距 ${distanceKm!.toStringAsFixed(1)}km',
      ];
      DeviceBridge.updateLockCard(
          '$displayTa · ${partnerOnline ? '在线' : '离线'}', parts.join(' · '));
    }
    if (!bound) return;
    // 打开/关闭手机事件队列 -> 报备时间线
    if (consentEffective('手机状态')) {
      final events = await DeviceBridge.drainEvents();
      // 根因修复(2026-12-21视频刷屏): 以前队列里每次亮屏/解锁/熄屏
      // 都逐条 publish, 后台积压几十条会在同一分钟全部涌进消息页。
      // 现在: 亮屏+紧随解锁合并成一条解锁; 短暂亮熄(<1分钟)不报;
      // 一批积压只报最后状态一条; 5分钟内最多报一条。
      if (events.isNotEmpty) {
        final sorted = [...events]..sort((a, b) =>
            (((a['at'] as num?) ?? 0).toInt())
                .compareTo(((b['at'] as num?) ?? 0).toInt()));
        // 只保留有意义的最后事件: 优先解锁/熄屏, 纯亮屏不单独报
        Map<String, dynamic>? chosen;
        for (final e in sorted.reversed) {
          final k = (e['type'] ?? e['kind']) as String? ?? '';
          if (k == 'user_present' || k == 'screen_off') { chosen = e; break; }
        }
        chosen ??= sorted.last;
        final kind = (chosen['type'] ?? chosen['kind']) as String? ?? '';
        final at = ((chosen['at'] as num?) ?? 0).toInt();
        final mins = ((chosen['screenOnMs'] as num?) ?? (chosen['sinceLastMs'] as num?)) == null ? null : (((chosen['screenOnMs'] as num?) ?? (chosen['sinceLastMs'] as num?))!.toInt() ~/ 60000);
        final nowMs2 = DateTime.now().millisecondsSinceEpoch;
        final stale = at > 0 && nowMs2 - at > 30 * 60 * 1000;
        final throttled = nowMs2 - _lastScreenReportAt < 5 * 60 * 1000;
        final shortUse = kind == 'screen_off' && mins != null && mins < 1;
        if (!stale && !throttled && !shortUse) {
          final dur = mins == null ? '' : '，使用时长 $mins 分钟';
          final text = switch (kind) {
            'screen_off' => '$displayMe 关闭了手机$dur',
            'user_present' => '$displayMe 解锁了手机',
            _ => '',
          };
          if (text.isNotEmpty) {
            _lastScreenReportAt = nowMs2;
            SyncService.I.publish({'type': 'device_event', 'text': text});
          }
        }
      }
      // 夜深还没睡: 23点后屏幕还亮着, 每晚提醒一次
      final now = DateTime.now();
      if (now.hour >= 23 && myDeviceState['screenOn'] == true) {
        final key = 'night|$todayKey';
        if (!timelineKeys.contains(key)) {
          timelineKeys.add(key);
          SyncService.I.publish(
              {'type': 'device_event', 'text': '夜深了，$displayMe 还没睡'});
        }
      }
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // 打开App报备: 双方同意App使用统计(+Plus)才报; 每分钟查一次
    // 使用统计会话, 只报最近5分钟内新打开的最新一个应用(切一串只报
    // 最后那个, 接收端再按10分钟合并), 自己/桌面/系统组件不报。
    if (consentEffective('App使用统计') &&
        nowMs - _lastAppOpenCheckAt > 60000) {
      _lastAppOpenCheckAt = nowMs;
      final usage = await DeviceBridge.usageStats(0);
      final sessions = (usage['timeline'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) {
            final start = (e['start'] as num?)?.toInt() ?? 0;
            final pkg = e['pkg'] as String? ?? '';
            final name = (e['name'] as String? ?? '').trim();
            return start > _lastAppOpenStart &&
                nowMs - start < 5 * 60 * 1000 &&
                pkg != 'com.xiaofangkuai.couple_space' &&
                !pkg.contains('launcher') &&
                !pkg.startsWith('com.android.systemui') &&
                name.isNotEmpty && name != '其他应用';
          })
          .toList()
        ..sort((a, b) => ((b['start'] as num?) ?? 0)
            .compareTo((a['start'] as num?) ?? 0));
      if (sessions.isNotEmpty) {
        final latest = sessions.first;
        _lastAppOpenStart = (latest['start'] as num).toInt();
        // 应用名属敏感使用数据: 只走自有服务器通道, 服务端校验双方同意+Plus
        SyncService.I.publishOwnOnly({
          'type': 'app_open',
          'app': (latest['name'] as String).trim(),
          'at': _lastAppOpenStart,
        });
        save();
      }
    }
    // App使用统计/通话记录: 每小时同步一次, 不刷屏
    if (nowMs - _lastUsageSyncAt > 3600000) {
      _lastUsageSyncAt = nowMs;
      if (consentEffective('App使用统计')) {
        final usage = await DeviceBridge.usageStats(0);
        if (usage.isNotEmpty) {
          SyncService.I.publishOwnOnly({'type': 'usage_stats', 'usage': usage});
        }
      }
      if (consentEffective('通话记录')) {
        final calls = await DeviceBridge.callLogs();
        if (calls.isNotEmpty) {
          // 通话含完整号码: 只走自有服务器通道(服务端校验双方同意+Plus), 不经公开 MQTT
          SyncService.I.publishOwnOnly({'type': 'call_log', 'calls': calls});
          final latest = calls.first;
          final at = (latest['at'] as num?)?.toInt() ?? 0;
          if (at > 0 && at != _lastCallReportAt && nowMs - at < 3600000) {
            _lastCallReportAt = at;
            SyncService.I.publish({
              'type': 'device_event',
              'text': '$displayMe 有一条新的${latest['type'] == 'outgoing' ? '去电' : '通话'}记录',
            });
          }
        }
      }
    }
    _checkGeofences();
    // 后台被删/心跳离线: 对方超10分钟没消息提醒一次
    if (bound && lastPartnerAt > 0 &&
        nowMs - lastPartnerAt > 600000 &&
        _offlineNotifiedFor != lastPartnerAt) {
      _offlineNotifiedFor = lastPartnerAt;
      addTimelineOnce('offline|$lastPartnerAt',
          '$displayTa 已超过10分钟没消息，可能关了后台或没电了');
      _notifyIfBackground('$displayTa 超过10分钟没消息');
    }
  }

  void _checkGeofences({bool announceInitial = false}) {
    if (!isMember) return; // 定位提醒 Aimely Plus 专属, 过期自动停用
    if (myLat == null || myLng == null) return;
    for (final g in geofences) {
      if (g['enabled'] == false) continue;
      final lat = (g['lat'] as num?)?.toDouble();
      final lng = (g['lng'] as num?)?.toDouble();
      final radius = (g['radius'] as num?)?.toDouble() ?? 500;
      if (lat == null || lng == null) continue;
      final d = Geolocator.distanceBetween(myLat!, myLng!, lat, lng);
      final inside = d <= radius;
      final id = g['id']?.toString() ?? '';
      final was = _geofenceInside[id];
      _geofenceInside[id] = inside;
      final changed = was != null && was != inside;
      final initialInside = announceInitial && was == null && inside;
      if (changed || initialInside) {
        final text = inside
            ? '$displayMe 到达了「${g['name']}」'
            : '$displayMe 离开了「${g['name']}」';
        addTimelineOnce(
            'geo-self|$id|$inside|${DateTime.now().millisecondsSinceEpoch ~/ 60000}',
            text,
            mine: true);
        // 到达/离开属于位置信息, 双方同意定位共享才发给对方
        if (consentEffective('定位共享')) {
          SyncService.I.publishReliable(
              {'type': 'geofence_event', 'text': text});
        }
      }
    }
  }

  void publishGeofences() {
    SyncService.I.publishReliable({
      'type': 'geofence_state',
      'places': geofences,
      'deleted': deletedGeofenceIds.toList(),
    });
    save();
    notifyListeners();
  }

  /// 添加定位提醒: 用缓存位置秒加, 服务端登记后台跑, 不等定位刷新
  String? addGeofenceHere(String name, double radius) {
    if (!isMember) return '定位提醒是 Aimely Plus 专属，开通后两个人一起生效';
    if (myLat == null || myLng == null) return null;
    final place = <String, dynamic>{
      'id': 'g${DateTime.now().millisecondsSinceEpoch}',
      'name': name.trim().isEmpty ? '地点' : name.trim(),
      'lat': myLat,
      'lng': myLng,
      'radius': radius,
      'enabled': true,
    };
    geofences.add(place);
    publishGeofences();
    if (!myLocationAlways) requestBackgroundLocation();
    _checkGeofences(announceInitial: true);
    () async {
      try {
        final r = await _sb?.rpc('upsert_geofence', params: {
          'p_id': null,
          'p_name': place['name'],
          'p_lat': place['lat'],
          'p_lng': place['lng'],
          'p_radius': radius.toInt(),
          'p_enabled': true,
        });
        if (r is Map && r['id'] != null) {
          place['serverId'] = r['id'];
          save();
        }
      } catch (_) {}
      await refreshMyStatus();
      _checkGeofences(announceInitial: true);
    }();
    return consentEffective('定位共享')
        ? '定位提醒已添加并同步，你现在就在提醒范围内会立即通知'
        : '定位提醒已添加；双方同意「定位共享」后，到达/离开才会通知对方';
  }

  void deleteGeofence(Map<String, dynamic> g) {
    final id = g['id']?.toString() ?? '';
    if (id.isNotEmpty) deletedGeofenceIds.add(id);
    geofences.remove(g);
    _geofenceInside.remove(id);
    publishGeofences();
    final serverId = g['serverId'];
    if (serverId != null) {
      () async {
        try {
          await _sb?.rpc('delete_geofence', params: {'p_id': serverId});
        } catch (_) {}
      }();
    }
  }

  /// 录音上传 Supabase Storage(voice-notes 私有桶)返回签名链接;
  /// 桶未部署/网络失败返回空, 调用方按体积回退或报错。
  Future<String> _uploadVoiceNote(String b64) async {
    final sb = _sb;
    final uid = sb?.auth.currentUser?.id ?? '';
    if (sb == null || uid.isEmpty) return '';
    try {
      final bytes = base64Decode(b64);
      final path = '$uid/${DateTime.now().millisecondsSinceEpoch}'
          '${Random().nextInt(99999)}.m4a';
      await sb.storage.from('voice-notes').uploadBinary(path, bytes,
          fileOptions: const FileOptions(contentType: 'audio/mp4'));
      return await sb.storage.from('voice-notes')
          .createSignedUrl(path, 3600);
    } catch (_) { return ''; }
  }

  Future<void> sendCommand(String command,
      {String text = '', String data = '', int durMs = 0}) async {
    // 敏感命令先过会员+双方同意门, 不满足不发任何通道 (服务端再校验一遍)
    final consentKey = switch (command) {
      'lock' => '远程锁屏',
      'screenshot' => '实时截屏',
      'voice' => '录音播报',
      _ => '',
    };
    if (consentKey.isNotEmpty && !consentEffective(consentKey)) {
      final ctx = navKey.currentContext;
      if (ctx != null) {
        toast(ctx, isMember
            ? '双方都同意「$consentKey」后才能用'
            : '「$consentKey」是 Aimely Plus 专属，开通后两个人一起生效');
        if (!isMember) push(ctx, const MemberPage());
      }
      return;
    }
    // 录音先传 Storage 传链接, 不塞 base64 进消息(400KB 通道上限会丢);
    // 上传失败且体积够小才回退旧通道, 大录音明确报错不静默丢
    var voiceUrl = '';
    if (command == 'voice' && data.isNotEmpty) {
      voiceUrl = await _uploadVoiceNote(data);
      if (voiceUrl.isEmpty && data.length > 350000) {
        final ctx = navKey.currentContext;
        if (ctx != null) toast(ctx, '录音上传失败，请检查网络后重试');
        return;
      }
    }
    final cmdId = 'cmd${DateTime.now().millisecondsSinceEpoch}';
    SyncService.I.publishReliable({
      'type': 'command',
      'command': command,
      'cmdId': cmdId,
      'text': text,
      if (voiceUrl.isNotEmpty) 'voiceUrl': voiceUrl
      else if (data.isNotEmpty) 'data': data,
      if (durMs > 0) 'durMs': durMs,
    });
    // 回执超时: 对方离线/后台被杀不再干等, 明确提示
    lastCommandStatus = '指令已发送，等待 $displayTa 手机回执…';
    notifyListeners();
    final waitSecs = command == 'voice' ? 30 + (durMs ~/ 1000) : 30;
    _pendingCommands[cmdId]?.cancel();
    _pendingCommands[cmdId] = Timer(Duration(seconds: waitSecs), () {
      _pendingCommands.remove(cmdId);
      lastCommandStatus = '$displayTa 手机暂无回执，可能离线或后台被系统冻结，请让 Ta 打开 Aimely 后重试';
      notifyListeners();
      final ctx = navKey.currentContext;
      if (ctx != null) toast(ctx, lastCommandStatus);
    });
    // 后台审计: 命令入服务端台账, 未同意服务端拒绝 (录音数据不入台账, 只记时长)
    try {
      await _sb?.rpc('send_command', params: {
        'p_command': command,
        'p_payload': {'text': text, if (durMs > 0) 'durMs': durMs},
      });
    } catch (_) {}
  }

  Future<void> _executeCommand(
      Map<String, dynamic> m, String displayName) async {
    final command = m['command'] as String? ?? '';
    final text = m['text'] as String? ?? '';
    String result;
    switch (command) {
      case 'lock':
        if (!consentEffective('远程锁屏')) {
          result = '$displayMe 未同意远程锁屏，锁机未执行';
        } else {
          final ok = await DeviceBridge.lockNow();
          result = ok ? '$displayMe 的手机已锁定' : '$displayMe 锁机失败，未授权设备管理员';
        }
        break;
      case 'screenshot':
        if (!consentEffective('实时截屏')) {
          result = '$displayMe 未同意实时截屏';
        } else {
          var shot = await DeviceBridge.captureScreen();
          if (shot == null) {
            final granted = await DeviceBridge.requestScreenCapture();
            if (granted) shot = await DeviceBridge.captureScreen();
          }
          if (shot != null && shot.isNotEmpty) {
            SyncService.I.publish({'type': 'screen_shot', 'data': shot});
            result = '$displayMe 的实时截屏已发送';
          } else {
            result = '$displayMe 截屏失败，需在手机上确认录屏授权';
          }
        }
        break;
      case 'speak':
        return; // 文字播报已去掉, 旧版本消息静默忽略
      case 'voice':
        if (!consentEffective('录音播报')) {
          result = '$displayMe 未同意录音播报，录音未播放';
        } else {
          var data = m['data'] as String? ?? '';
          final voiceUrl = m['voiceUrl'] as String? ?? '';
          if (data.isEmpty && voiceUrl.isNotEmpty) {
            try {
              final r = await http.get(Uri.parse(voiceUrl))
                  .timeout(const Duration(seconds: 30));
              if (r.statusCode == 200) data = base64Encode(r.bodyBytes);
            } catch (_) {}
          }
          final secs = (((m['durMs'] as num?)?.toInt() ?? 0) / 1000).ceil();
          addTimelineOnce('voice|${m['mid']}',
              '$displayName 发来录音播报（$secs秒），正在播放');
          _notifyIfBackground('$displayName 发来录音播报');
          final ok = data.isNotEmpty && await DeviceBridge.playAudio(data);
          result = ok
              ? '录音已在 $displayMe 手机播放完（$secs秒）'
              : '录音播报失败';
          if (ok) {
            addTimelineOnce(
                'voice_done|${m['mid']}', '$displayName 的录音播报已播放完');
          }
        }
        break;
      default:
        return;
    }
    SyncService.I.publish({'type': 'command_ack', 'text': result, 'cmdId': m['cmdId'] ?? ''});
    try {
      final cmds = await _sb?.rpc('list_commands', params: {'p_limit': 5});
      if (cmds is List) {
        for (final c in cmds.whereType<Map>()) {
          if (c['command'] == command && c['mine'] == false) {
            await _sb?.rpc('ack_command', params: {
              'p_id': c['id'],
              'p_status': 'acked',
              'p_payload': {'result': result},
            });
            break;
          }
        }
      }
    } catch (_) {}
  }

  void sendTyping() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!bound || now - _lastTypingSentAt < 3000) return;
    _lastTypingSentAt = now;
    SyncService.I.publish({'type': 'typing'});
  }

  /// 实时已读: 只在消息页真正看到对方消息时回执, 带已读到的消息 ts;
  /// 对方据此判定最后一条我的消息已读/未读, 不再是固定装饰。
  void sendReadReceipt() {
    if (!bound) return;
    var upTo = 0;
    for (final e in timeline) {
      if (!e.mine && !e.isReport && e.ts > upTo) upTo = e.ts;
    }
    if (upTo <= 0 || upTo <= _lastReadSentUpTo) return;
    _lastReadSentUpTo = upTo;
    SyncService.I.publish({
      'type': 'read_receipt',
      'readAt': DateTime.now().millisecondsSinceEpoch,
      'readUpToTs': upTo,
    });
  }


  // ---------- 头像 ----------
  /// 设置我的头像(裁剪后的 jpeg 字节): 本地存 + 同步缩略图给对方
  void setMyAvatar(Uint8List jpegBytes) {
    myAvatarB64 = base64Encode(jpegBytes);
    notifyListeners();
    save();
    publishAvatar();
  }

  void publishAvatar() {
    if (coupleCode.isEmpty || myAvatarB64.isEmpty) return;
    SyncService.I.publish({'type': 'avatar', 'data': myAvatarB64});
  }

  // ---------- 情侣相册 ----------
  String _albumScope = '';
  String get _currentAlbumScope {
    final email = accountEmail.trim().toLowerCase();
    if (email.isEmpty) return '';
    // 账号 + 情侣码双隔离: 换账号或换绑定对象都看不到旧相册
    var h = 5381;
    final raw = '$email|${coupleCode.trim()}';
    for (final c in raw.codeUnits) {
      h = ((h << 5) + h + c) & 0x7fffffff;
    }
    return 's$h';
  }

  Future<void> _loadAlbum() async {
    final scope = _currentAlbumScope;
    if (scope.isEmpty) {
      album.clear();
      deletedPhotoIds.clear();
      return;
    }
    if (scope == _albumScope) return;
    _albumScope = scope;
    try {
      var raw = await readAlbumMetaScoped(scope);
      var legacy = false;
      if (raw == null) {
        raw = await readAlbumMeta();
        legacy = raw != null;
      }
      if (raw == null) {
        album.clear();
        deletedPhotoIds.clear();
        notifyListeners();
        return;
      }
      final j = jsonDecode(raw) as Map<String, dynamic>;
      var photos = (j['photos'] as List? ?? [])
          .whereType<Map>()
          .map((e) => AlbumPhoto.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (legacy) {
        // 旧版元数据没记账号, 全量加载会串号。只认领 owner 与当前
        // 我/对方称呼一致的照片, 其余留在旧文件里不展示、不删除。
        final names = {displayMe, displayTa, me, ta}
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet();
        photos = photos.where((e) => names.contains(e.owner.trim())).toList();
      }
      album
        ..clear()
        ..addAll(photos);
      deletedPhotoIds
        ..clear()
        ..addAll((j['deleted'] as List? ?? []).map((e) => e.toString()));
      album.sort((a, b) => b.ts.compareTo(a.ts));
      notifyListeners();
      if (legacy) await _saveAlbum();
    } catch (_) {}
  }

  Future<void> _saveAlbum() async {
    final scope = _currentAlbumScope;
    if (scope.isEmpty) return;
    _albumScope = scope;
    try {
      await saveAlbumMetaScoped(scope, jsonEncode({
        'scope': scope,
        'photos': album.map((e) => e.toJson()).toList(),
        'deleted': deletedPhotoIds.toList(),
      }));
    } catch (_) {}
  }

  /// 上传照片: 原图(压缩后)存本机, 缩略图经情侣码同步给对方
  Future<String> addAlbumPhoto(Uint8List picked, String caption) async {
    final decoded = img.decodeImage(picked);
    if (decoded == null) return '这张图读不出来，换一张试试';
    final full = decoded.width > 1600
        ? img.copyResize(decoded, width: 1600)
        : decoded;
    final fullBytes = Uint8List.fromList(img.encodeJpg(full, quality: 82));
    final thumbImg = img.copyResize(decoded,
        width: decoded.width >= decoded.height ? 360 : null,
        height: decoded.height > decoded.width ? 360 : null);
    final thumbB64 =
        base64Encode(img.encodeJpg(thumbImg, quality: 68));
    final id =
        'ph${DateTime.now().millisecondsSinceEpoch}${Random().nextInt(9999)}';
    await savePhotoBytes(id, fullBytes);
    final photo = AlbumPhoto(
      id: id,
      ts: DateTime.now().millisecondsSinceEpoch,
      owner: displayMe,
      mine: true,
      caption: caption.trim(),
      thumbB64: thumbB64,
    );
    album.insert(0, photo);
    notifyListeners();
    await _saveAlbum();
    SyncService.I.publish({'type': 'photo', 'photo': photo.toJson()});
    return '照片已上传，对方打开 App 就能看到';
  }

  Future<void> deleteAlbumPhoto(AlbumPhoto photo) async {
    album.removeWhere((e) => e.id == photo.id);
    deletedPhotoIds.add(photo.id);
    notifyListeners();
    await deletePhotoBytes(photo.id);
    await _saveAlbum();
    SyncService.I.publish({'type': 'photo_delete', 'id': photo.id});
  }

  void _onAlbumPhoto(Map<String, dynamic> j) {
    if (!bound || accountEmail.isEmpty) return;
    final photo = AlbumPhoto.fromJson(j);
    if (photo.id.isEmpty || deletedPhotoIds.contains(photo.id)) return;
    if (album.any((e) => e.id == photo.id)) return;
    album.insert(0, photo.copyWith(mine: false));
    album.sort((a, b) => b.ts.compareTo(a.ts));
    notifyListeners();
    _saveAlbum();
  }

  /// 对方上线时交换相册清单: 只补对方缺的缩略图, 不重复发大包
  void _publishAlbumIds() {
    if (!bound) return;
    SyncService.I.publish({
      'type': 'album_ids',
      'ids': album.where((e) => e.mine).map((e) => e.id).toList(),
    });
  }

  // ---------- 100件小事 ----------
  int get todoTotal =>
      presetTodos.length -
      todoDeleted.where((e) => e.startsWith('p')).length +
      todoCustom.where((e) => !todoDeleted.contains(e.id)).length;
  int get todoDoneCount => todoDone
      .where((e) => !todoDeleted.contains(e))
      .length
      .clamp(0, todoTotal);

  void toggleTodo(String id, bool done) {
    done ? todoDone.add(id) : todoDone.remove(id);
    notifyListeners();
    save();
    publishTodoState();
  }

  void addTodoCustom(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    todoCustom.add(TodoCustom(
        id: 'c${DateTime.now().millisecondsSinceEpoch}${Random().nextInt(999)}',
        text: t,
        ts: DateTime.now().millisecondsSinceEpoch));
    notifyListeners();
    save();
    publishTodoState();
  }

  void deleteTodo(String id) {
    todoDeleted.add(id);
    todoDone.remove(id);
    notifyListeners();
    save();
    publishTodoState();
  }

  void publishTodoState() {
    if (coupleCode.isEmpty) return;
    SyncService.I.publish({
      'type': 'todo_state',
      'done': todoDone.toList(),
      'deleted': todoDeleted.toList(),
      'custom': todoCustom.map((e) => e.toJson()).toList(),
    });
  }

  void _onTodoState(Map<String, dynamic> m) {
    var changed = false;
    for (final e in (m['done'] as List? ?? [])) {
      if (todoDone.add(e.toString())) changed = true;
    }
    for (final e in (m['deleted'] as List? ?? [])) {
      if (todoDeleted.add(e.toString())) changed = true;
    }
    for (final e in (m['custom'] as List? ?? [])) {
      final c = TodoCustom.fromJson(e as Map<String, dynamic>);
      if (c.id.isNotEmpty && !todoCustom.any((x) => x.id == c.id)) {
        todoCustom.add(c);
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      save();
    }
  }

  void update(VoidCallback fn) {
    fn();
    notifyListeners();
    save();
  }

  /// 切主题: 立刻写全局调色板+通知重绘, 不用杀后台重进;
  /// 官方奶油粉免费, 任何时候都能切回。
  void setTheme(String name) {
    if (name != '奶油粉' && !canUseExclusiveTheme) name = '奶油粉';
    themeName = name;
    AimelyPalette.apply(accent: themeAccent, bg: appBg,
        official: name == '奶油粉');
    notifyListeners();
    save();
  }

  void setAlbumFrame(String frame) {
    if (frame != '无相框' && !canUseExclusiveFrame) frame = '无相框';
    albumFrame = frame;
    notifyListeners();
    save();
  }
}

class ChatItem {
  const ChatItem(this.text,
      {required this.mine, required this.time, this.isReport = false,
      this.mid = '', this.ts = 0});
  final String text;
  final bool mine;
  final String time;
  final bool isReport;
  final String mid;
  final int ts; // 发送时刻(ms), 已读判定用; 旧消息为 0 不显示已读状态
  Map<String, dynamic> toJson() => {
        'text': text, 'mine': mine, 'time': time,
        'isReport': isReport, 'mid': mid, 'ts': ts,
      };
  factory ChatItem.fromJson(Map<String, dynamic> j) => ChatItem(
        j['text'] as String? ?? '',
        mine: j['mine'] == true,
        time: j['time'] as String? ?? '',
        isReport: j['isReport'] == true,
        mid: j['mid'] as String? ?? '',
        ts: (j['ts'] as num?)?.toInt() ?? 0,
      );
}


/// 情侣相册照片: 原图存本机, thumbB64 缩略图同步给对方
class AlbumPhoto {
  const AlbumPhoto({
    required this.id,
    required this.ts,
    required this.owner,
    required this.mine,
    required this.caption,
    required this.thumbB64,
  });
  final String id;
  final int ts;
  final String owner;
  final bool mine;
  final String caption;
  final String thumbB64;
  // 缩略图字节缓存: 旧版每次 build 都 base64Decode 出新 Uint8List,
  // Image.memory 缓存未命中重新解码, 同步通知一来整页照片一闪一闪
  static final _thumbCache = <String, Uint8List?>{};
  Uint8List? get thumbBytes {
    final key = '$id:${thumbB64.length}:${thumbB64.hashCode}';
    if (_thumbCache.containsKey(key)) return _thumbCache[key];
    Uint8List? bytes;
    try {
      bytes = base64Decode(thumbB64);
    } catch (_) {
      bytes = null;
    }
    if (_thumbCache.length > 200) _thumbCache.clear();
    _thumbCache[key] = bytes;
    return bytes;
  }

  AlbumPhoto copyWith({bool? mine}) => AlbumPhoto(
        id: id,
        ts: ts,
        owner: owner,
        mine: mine ?? this.mine,
        caption: caption,
        thumbB64: thumbB64,
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'ts': ts,
        'owner': owner,
        'mine': mine,
        'caption': caption,
        'thumbB64': thumbB64,
      };
  factory AlbumPhoto.fromJson(Map<String, dynamic> j) => AlbumPhoto(
        id: j['id'] as String? ?? '',
        ts: (j['ts'] as num?)?.toInt() ?? 0,
        owner: j['owner'] as String? ?? '',
        mine: j['mine'] == true,
        caption: j['caption'] as String? ?? '',
        thumbB64: j['thumbB64'] as String? ?? '',
      );
}

class TodoCustom {
  const TodoCustom({required this.id, required this.text, required this.ts});
  final String id;
  final String text;
  final int ts;
  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'ts': ts};
  factory TodoCustom.fromJson(Map<String, dynamic> j) => TodoCustom(
        id: j['id'] as String? ?? '',
        text: j['text'] as String? ?? '',
        ts: (j['ts'] as num?)?.toInt() ?? 0,
      );
}

/// 一起做的事情: 预置 100 件小事, 可增删打卡, 双人同步
const presetTodos = <String>[
  '一起看一次日出',
  '一起看一次日落',
  '牵手散步一小时',
  '一起做一顿饭',
  '为对方做早餐',
  '一起吃火锅',
  '一起吃路边摊',
  '给对方剥一次虾',
  '一起喝同一杯奶茶',
  '一起逛菜市场',
  '一起去超市采购',
  '一起看一场电影',
  '一起追完一部剧',
  '一起听一首老歌',
  '为对方唱一首歌',
  '一起拍一组合照',
  '拍一张搞怪自拍',
  '一起去公园野餐',
  '一起放风筝',
  '一起看星星',
  '一起淋一场小雨',
  '一起踩落叶',
  '一起堆雪人',
  '一起打雪仗',
  '一起去海边',
  '一起爬一座山',
  '一起骑单车兜风',
  '一起坐一次摩天轮',
  '一起去游乐园',
  '一起抓娃娃',
  '一起玩一次桌游',
  '一起拼一幅拼图',
  '一起搭积木',
  '一起画一幅画',
  '互写一封信',
  '写一张小纸条藏起来',
  '一起记一次日记',
  '一起列愿望清单',
  '一起存一笔小钱',
  '给对方一个惊喜',
  '记住对方的生日并庆祝',
  '一起过一个纪念日',
  '一起跨年倒数',
  '一起看烟花',
  '一起包饺子',
  '一起做蛋糕',
  '一起煮一碗面',
  '一起吃冰淇淋',
  '一起喝热可可',
  '一起去咖啡馆发呆',
  '一起去书店',
  '互送一本书',
  '一起读同一本书',
  '一起学一句话方言',
  '一起学做一道新菜',
  '教对方一个小技能',
  '一起运动半小时',
  '一起跑步',
  '一起做瑜伽',
  '一起跳一支舞',
  '给对方按摩肩膀',
  '给对方吹头发',
  '一起敷面膜',
  '一起泡脚',
  '一起早睡一次',
  '一起赖床到中午',
  '互道晚安一百天',
  '一起看月亮',
  '一起种一盆植物',
  '一起养一盆多肉',
  '一起喂流浪猫',
  '一起去动物园',
  '一起去博物馆',
  '一起去看展览',
  '一起坐火车旅行',
  '一起去一个新城市',
  '一起住民宿',
  '一起看一次演唱会',
  '一起去夜市',
  '一起吃夜宵',
  '一起喝一杯小酒',
  '一起聊聊小时候',
  '聊聊彼此的梦想',
  '一起规划一次旅行',
  '一起拍旅行vlog',
  '做一本相册',
  '一起整理照片',
  '换一次情侣头像',
  '用一次情侣壁纸',
  '一起戴情侣手链',
  '互送一个小礼物',
  '一起去寺庙祈福',
  '一起放孔明灯',
  '一起看樱花',
  '一起赏秋叶',
  '一起在雪地写名字',
  '一起拥抱一分钟',
  '在对方耳边说喜欢',
  '一起完成365天打卡',
  '一起变老',
];

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;
  int _prevTab = 0;
  bool _loginSkipped = false; // 首次流程点了暂不登录, 本次先填资料逛逛

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Store.I.load();
    // 打开 App 自动检查更新并弹窗, 不用手动点; 稍等首帧和登录态稳定再弹
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 1200), () {
        if (mounted) checkUpdate(context);
      });
    });
    // 截图/预览用: ?tab=1..3 ?page=bind|auth|watch|location
    final q = Uri.base.queryParameters;
    tab = int.tryParse(q['tab'] ?? '') ?? 0;
    final page = q['page'];
    if (page != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final pages = <String, Widget>{
          'bind': const BindPage(),
          'auth': const AuthPage(),
          'location': const LocationPage(),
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
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从后台切回 App 也自动检查更新(内部有节流和同版只弹一次, 不反复骚扰)
    if (state == AppLifecycleState.resumed && mounted) {
      checkUpdate(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = Uri.base.queryParameters;
    final preview = q.containsKey('tab') || q.containsKey('page');
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        if (!preview && Store.I.loaded && Store.I.loggedIn &&
            Store.I.accountBanned) {
          // 账号被封禁: 只显示封禁页+申诉入口, 不进我们的空间
          return const BannedPage();
        }
        if (!preview && Store.I.loaded && Store.I.me.isEmpty &&
            !Store.I.loggedIn && !_loginSkipped) {
          // 首次流程: 先登录/注册, 登录后再登记资料
          return AccountPage(
              firstFlow: true,
              onSkip: () => setState(() => _loginSkipped = true));
        }
        if (!preview && Store.I.loaded && Store.I.me.isEmpty) {
          // 已登录(或暂不登录)但还没填名字身份: 登记资料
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
      backgroundColor: Store.I.appBg,
      body: CuteBackground(
        child: SafeArea(
        bottom: false,
        // 切页瞬时完成: 重页面滑动过渡在真机逐帧掉帧, 直接换页最跟手
        child: KeyedSubtree(
            key: ValueKey('$tab-${Store.I.themeName}'), child: pages[tab]),
        ),
      ),
      bottomNavigationBar: _CapsuleNav(
        index: tab,
        onTap: (i) => setState(() {
          _prevTab = tab;
          tab = i;
          HapticFeedback.selectionClick();
          Store.I.shellTab = i;
          if (i == 1 && Store.I.unreadChat > 0) {
            Store.I.unreadChat = 0;
            Store.I.save();
          }
          if (i == 2) {
            // 进活动中心实时拉服务端: 365连续/任务已领/积分都是最新
            Store.I.syncPartnerCheckins();
            Store.I.syncServerAssets(force: true);
          }
        }),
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
      ('compass', '活动'),
      ('person', '我的'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: pink.withValues(alpha: 0.14),
              blurRadius: 0,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: index == i,
                  label: items[i].$2,
                  child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    constraints: const BoxConstraints(minHeight: 56),
                    decoration: BoxDecoration(
                      color: index == i ? pinkSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AnimatedScale(
                              scale: index == i ? 1.18 : 1,
                              duration: const Duration(milliseconds: 140),
                              curve: Curves.easeOutCubic,
                              child: Opacity(
                                opacity: index == i ? 1 : 0.68,
                                child: StickerIcon(items[i].$1, size: 30, bare: true),
                              ),
                            ),
                            if (index == i)
                              Positioned(
                                right: -8,
                                top: -8,
                                child: TweenAnimationBuilder<double>(
                                  key: ValueKey('navheart-$i'),
                                  tween: Tween(begin: 0, end: 1),
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOutBack,
                                  builder: (_, t, child) => Transform.translate(
                                    offset: Offset(0, -4 * t),
                                    child: Transform.scale(scale: t, child: child),
                                  ),
                                  child: const StickerIcon('heart', size: 16, bare: true),
                                ),
                              ),
                            if (i == 1 && Store.I.unreadChat > 0)
                              Positioned(
                                right: -10,
                                top: -4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: pink,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    Store.I.unreadChat > 99
                                        ? '99+'
                                        : '${Store.I.unreadChat}',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Text(
                          items[i].$2,
                          style: TextStyle(
                            fontSize: 11,
                            color: index == i ? pink : subInk,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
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

// 标题不再自己做 420ms 淡入上浮: 页面切换本身已有过渡, 两层动画叠加
// 是掉帧来源之一, 标题静态跟随页面一起进来即可, 手绘感不变。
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
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w900,
              color: ink,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(width: 8),
          const StickerIcon('heart', size: 38, bare: true),
        ],
      ),
      if (sub != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(sub, style: TextStyle(color: subInk, fontSize: 13)),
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
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Row(children: [
        const StickerIcon('heart', size: 24, bare: true),
        const SizedBox(width: 10),
        Expanded(child: Text(msg, style: const TextStyle(height: 1.4))),
      ]),
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 96),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Colors.white, width: 1.5)),
      duration: const Duration(seconds: 2),
    ),
  );
}

/// 紧急联系一键拨打: 没填号码当场填保存, 填了确认后调起系统拨号。
/// 旧版没填只弹一句提示去别处填, 看起来像功能没实现。
Future<void> callPartner(BuildContext context) async {
  var raw = Store.I.partnerPhone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (raw.replaceAll('+', '').length < 7) {
    final ctrl = TextEditingController(text: Store.I.partnerPhone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('紧急联系'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('先填 Ta 的手机号，保存后就能一键拨打。'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.phone,
            autofocus: true,
            decoration: cuteInput('Ta 的手机号'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存并拨打')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    raw = ctrl.text.replaceAll(RegExp(r'[^0-9+]'), '');
    if (raw.replaceAll('+', '').length < 7) {
      toast(context, '手机号好像不对，再检查一下');
      return;
    }
    Store.I.update(() => Store.I.partnerPhone = ctrl.text.trim());
  } else {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('紧急联系'),
        content: Text('拨打 Ta 的电话 $raw？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('拨打')),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
  }
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse('tel:$raw'),
        mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!opened && context.mounted) {
    await Clipboard.setData(ClipboardData(text: raw));
    if (context.mounted) toast(context, '没能打开拨号，号码已复制：$raw');
  }
}

void push(BuildContext context, Widget page) {
  Navigator.of(context).push(
    PageRouteBuilder(
      // 子页瞬时打开: 整页滑动过渡在真机一帧一帧, 去掉动画最跟手,
      // 手绘感靠页面本身。返回同样瞬时。
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => ListenableBuilder(
        listenable: Store.I,
        builder: (_, _) =>
            KeyedSubtree(key: ValueKey(Store.I.themeName), child: page),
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
      backgroundColor: AimelyPalette.official
          ? const Color(0xFFFFF8F3)
          : Store.I.appBg,
      appBar: AppBar(
        // 实色标题栏(与背景同色): 以前透明+内容延伸到标题栏下,
        // 顶部粉色渐变带挡住滚动内容一截。现标题栏独立占位,
        // 内容从标题栏下方开始滚, 不再被粉块挡。
        backgroundColor: AimelyPalette.official
            ? const Color(0xFFFFF8F3)
            : Store.I.appBg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        foregroundColor: ink,
        leading: Builder(
          builder: (ctx) => Semantics(
            button: true,
            label: '返回',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(ctx).maybePop();
              },
              child: const SizedBox(
                width: 48, height: 48,
                child: Center(
                  child: RotatedBox(
                    quarterTurns: 2,
                    child: StickerIcon('chevron', size: 30, bare: true),
                  ),
                ),
              ),
            ),
          ),
        ),
        title: Row(
          children: [
            Text(title,
                style: TextStyle(
                    fontWeight: FontWeight.w900, fontSize: 21, color: ink)),
            const SizedBox(width: 7),
            const StickerIcon('star', size: 26, bare: true),
          ],
        ),
      ),
      body: CuteBackground(child: child),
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
      backgroundColor: Store.I.appBg,
      body: CuteBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: 40),
              Center(
                child: GestureDetector(
                  onTap: () => pickAndSetAvatar(context),
                  child: ListenableBuilder(
                    listenable: Store.I,
                    builder: (context, _) => Column(
                      children: [
                        CuteAvatar(
                            name: Store.I.me.isEmpty ? '我' : Store.I.me,
                            size: 96,
                            blue: true,
                            imageBytes: Store.I.myAvatarBytes),
                        const SizedBox(height: 8),
                        Text('点这里选头像（可选）',
                            style: TextStyle(color: subInk, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text('欢迎来到 Aimely',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 27, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 8),
              Text(Store.I.loggedIn
                      ? '登录成功啦，再登记你的名字和身份，\n然后用随机配对码绑定另一半。绑定前不会有任何对方的数据。'
                      : '登记你的名字和身份，\n然后用随机配对码绑定另一半。绑定前不会有任何对方的数据。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subInk, height: 1.6)),
              const SizedBox(height: 28),
              clayCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('你的名字',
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
                    Text('你的身份',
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
                            style: TextStyle(color: subInk),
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
                          // 资料登记完直接进首页 (登录已在前面完成;
                          // 暂不登录的也先逛逛, 之后可在我的里登录)
                        },
                        icon: 'home',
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
                    : (s.bound ? '已绑定' : (s.pendingBind ? '等待对方确认' : '还没绑定另一半'))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  // 纪念日 + 对方状态
                  clayCard(
                    color: pinkSoft,
                    onTap: () => push(
                        context,
                        s.bound
                            ? const AnniversaryPage()
                            : const BindPage()),
                    child: Row(
                      children: [
                        Transform.rotate(angle: -0.06, child: const StickerIcon('rings', size: 66)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.bound
                                    ? '${s.displayMe} 和 ${s.displayTa} 在一起'
                                    : (s.pendingBind
                                        ? '等待对方确认绑定'
                                        : '还没绑定另一半'),
                                style: TextStyle(color: subInk),
                              ),
                              if (s.showDays)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    CountUp(
                                      s.days,
                                      style: TextStyle(
                                        fontSize: 40,
                                        fontWeight: FontWeight.w900,
                                        color: ink,
                                        height: 1.3,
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
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                      !s.bound
                                          ? (s.pendingBind
                                              ? '等对方输入配对码'
                                              : '点这里绑定另一半')
                                          : '点这里设置在一起的日子',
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
                            CuteAvatar(
                                name: s.bound && s.ta.isNotEmpty
                                    ? s.ta
                                    : '?',
                                imageBytes: s.partnerAvatarBytes, online: s.bound && s.partnerOnline),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.bound ? s.displayTa : '对方未绑定',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: ink,
                                    ),
                                  ),
                                  Text(
                                    s.bound && s.partnerOnline
                                        ? '刚刚打开了 Aimely'
                                        : (s.bound
                                            ? '对方暂时不在线'
                                            : (s.pendingBind
                                                ? '等待对方确认'
                                                : '绑定后显示')),
                                    style: TextStyle(color: subInk, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            CuteTag(Text(!s.bound ? '未绑定' : (s.partnerOnline ? '在线' : '离线'))),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _Stat(Icons.directions_walk,
                                s.bound && s.partnerSteps != null ? '${s.partnerSteps}' : '--',
                                '对方步数')),
                            Expanded(child: _Stat(Icons.battery_charging_full,
                                s.bound && s.partnerBattery != null ? '${s.partnerBattery}%' : '--',
                                s.bound && s.partnerCharging ? '充电中' : '对方电量')),
                            // 网络: WiFi在线+名字 / 移动网络在线, 不分几G
                            Expanded(child: _Stat(Icons.wifi,
                                s.partnerNetworkValue, s.partnerNetworkSub)),
                            Expanded(child: _Stat(Icons.wb_sunny_outlined,
                                s.bound && s.partnerWeather.isNotEmpty
                                    ? s.partnerWeather.split(' ').last
                                    : '--',
                                s.bound && s.partnerWeather.isNotEmpty
                                    ? s.partnerWeather.split(' ').first
                                    : '对方天气')),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(s.partnerStatusFreshLabel,
                            style: TextStyle(
                                color: subInk, fontSize: 11)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // 功能入口: 常用 8 个两行 + 甜蜜小事 6 个三列两行, 不再多半行
                  Align(alignment: Alignment.centerLeft,
                    child: Text('常用功能', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: ink))),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 4, shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.82,
                    children: [
                      _Entry(Icons.location_on_outlined, '实时定位', pinkSoft, pink,
                          () => push(context, const LocationPage())),
                      _Entry(Icons.route_outlined, '定位轨迹', blueSoft, blue,
                          () => push(context, const TrackPage())),
                      _Entry(Icons.restaurant_outlined, '今天吃什么', yellowSoft, yellow,
                          () => push(context, const FoodPage())),
                      _Entry(Icons.favorite_border, '心动日常', pinkSoft, pink,
                          () => push(context, const DailyPage())),
                      _Entry(Icons.movie_outlined, '一起看片', purpleSoft, purple,
                          () => push(context, WatchPage(
                                me: s.displayMe, ta: s.displayTa,
                                defaultRoom: s.bound ? s.coupleCode : ''))),
                      _Entry(Icons.photo_library_outlined, '情侣相册', pinkSoft, pink,
                          () => push(context, const AlbumPage())),
                      _Entry(Icons.checklist_outlined, '100件小事', greenSoft, green,
                          () => push(context, const TodoPage())),
                      _Entry(Icons.link, '双人绑定', yellowSoft, yellow,
                          () => push(context, const BindPage())),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 4, shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.82,
                    children: [
                      _Entry(Icons.bar_chart_outlined, 'App使用统计', blueSoft, blue,
                          () => push(context, const UsageStatsPage()), kind: 'usage'),
                      _Entry(Icons.place_outlined, '定位提醒', pinkSoft, pink,
                          () => push(context, const GeofencePage()), kind: 'geoBell'),
                      _Entry(Icons.shield_outlined, '远程守护', purpleSoft, purple,
                          () => push(context, const RemoteGuardPage()), kind: 'guard'),
                      _Entry(Icons.phone_outlined, '通话记录', greenSoft, green,
                          () => push(context, const UsageStatsPage()), kind: 'callLog'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: CuteButton(
                      secondary: true,
                      onPressed: () => callPartner(context),
                      icon: 'sos',
                      child: Text(s.partnerPhone.trim().isEmpty
                          ? '紧急联系 · 填 Ta 手机号一键拨打'
                          : '紧急联系 · 一键拨打 Ta'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Align(alignment: Alignment.centerLeft,
                    child: Text('甜蜜小事', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: ink))),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 3, shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.05,
                    children: [
                      _Entry(Icons.menu_book_outlined, '情侣日记', pinkSoft, pink,
                          () => push(context, const DiaryPage())),
                      _Entry(Icons.star_border, '愿望清单', yellowSoft, yellow,
                          () => push(context, const WishPage())),
                      _Entry(Icons.sports_esports_outlined, '双人小游戏', blueSoft, blue,
                          () => push(context, const GamesPage())),
                      _Entry(Icons.mood_outlined, '心情打卡', greenSoft, green,
                          () => push(context, const MoodPage()), kind: moodKindFor(s.myMoodDay == s.todayKey ? s.myMood : '')),
                      _Entry(Icons.volunteer_activism_outlined, '和好按钮', purpleSoft, purple,
                          () => push(context, const ReconcilePage())),
                      _Entry(Icons.savings_outlined, '存钱罐', yellowSoft, yellow,
                          () => push(context, const JarPage())),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _CheckinHomeCard(),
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
      FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                  fontWeight: FontWeight.w700, height: 1.3, color: ink))),
      FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(fontSize: 11, height: 1.3, color: subInk))),
    ],
  );
}

class _Entry extends StatelessWidget {
  const _Entry(this.icon, this.label, this.bg, this.fg, this.onTap, {this.kind});
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;
  final String? kind; // 专属贴纸 kind, 优先于 icon 映射

  @override
  Widget build(BuildContext context) => clayCard(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        kind != null ? StickerIcon(kind!, size: 64) : iconTile(icon, bg, fg, 50),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
                fontSize: 12, height: 1.3, color: ink, fontWeight: FontWeight.w900),
          ),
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
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Store.I.sendReadReceipt());
  }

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
              const StickerIcon('chat', size: 84),
              const SizedBox(height: 12),
              Text(
                s.bound ? '还没有消息' : '还没绑定另一半',
                style: TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w900, color: ink),
              ),
              const SizedBox(height: 8),
              Text(
                s.bound
                    ? '对方的自动报备和聊天会出现在这里。\n发一句试试，只有对方能收到。'
                    : '绑定后这里才是你们的聊天和自动报备。\n未绑定时不会有任何对方的消息。',
                textAlign: TextAlign.center,
                style: TextStyle(color: subInk, height: 1.6),
              ),
              if (!s.bound) ...[
                const SizedBox(height: 16),
                CuteButton(
                  onPressed: () => push(context, const BindPage()),
                  icon: 'linkPair',
                  child: const Text('去双人绑定'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _bubble(ChatItem b, {bool showRead = false}) {
    final s = Store.I;
    final read = b.ts > 0 && s.partnerReadUpToTs >= b.ts;
    final readLabel = !showRead || b.ts <= 0
        ? ''
        : read
            ? 'Ta 已读 ${Store._hhmm(DateTime.fromMillisecondsSinceEpoch(s.partnerReadAt > 0 ? s.partnerReadAt : b.ts))}'
            : (s.partnerOnline ? 'Ta 未读' : 'Ta 未读 · 对方不在线');
    return Column(
      crossAxisAlignment: b.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
      Align(
      alignment: b.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: b.mine ? pink : (b.isReport ? yellowSoft : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(26),
            topRight: const Radius.circular(26),
            bottomLeft: Radius.circular(b.mine ? 26 : 8),
            bottomRight: Radius.circular(b.mine ? 8 : 26),
          ),
          border: Border.all(color: Colors.white, width: 2),
          // 消息气泡不用模糊阴影: 列表滚动逐帧光栅化大模糊是卡顿源
          boxShadow: [
            BoxShadow(
              color: ink.withValues(alpha: 0.06),
              blurRadius: 0,
              offset: const Offset(0, 2),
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
              Store.msgTimeLabel(b),
              style: TextStyle(
                fontSize: 10,
                color: b.mine ? Colors.white70 : subInk,
              ),
            ),
          ],
        ),
      ),
      ),
      if (readLabel.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(right: 6, bottom: 8),
          child: Text(readLabel,
              style: TextStyle(color: read ? pink : subInk, fontSize: 11,
                  fontWeight: read ? FontWeight.w800 : FontWeight.normal)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        // 显示层合并: 历史已刷屏的亮/熄/解锁报备连续出现时只留最后一条
        // 并标注合并条数, 旧数据不用删也不再刷屏。
        // 按真实时间排序: 旧版按收到顺序排, 回退重拉/积压补投的旧消息
        // 插在最后, 时间看起来乱跳。新消息带ts; 旧消息只有HH:mm,
        // 按今天推算、晚于当前时刻算昨天, 稳定排序同刻保持原序。
        int effTs(ChatItem e) {
          if (e.ts > 0) return e.ts;
          final parts = e.time.split(':');
          if (parts.length != 2) return 0;
          final h = int.tryParse(parts[0]) ?? 0;
          final min = int.tryParse(parts[1]) ?? 0;
          final now = DateTime.now();
          var t = DateTime(now.year, now.month, now.day, h, min);
          if (t.isAfter(now.add(const Duration(minutes: 5)))) {
            t = t.subtract(const Duration(days: 1));
          }
          return t.millisecondsSinceEpoch;
        }
        final indexed = s.timeline.asMap().entries.toList()
          ..sort((a, b) {
            final c = effTs(a.value).compareTo(effTs(b.value));
            return c != 0 ? c : a.key.compareTo(b.key);
          });
        final rawItems = indexed.map((e) => e.value).toList();
        final items = <ChatItem>[];
        // 合并分组: 手机状态一类、打开App一类, 两类不混并免得互相吞掉
        String mergeKind(ChatItem e) {
          if (!e.isReport) return '';
          if (e.mid.startsWith('appopen|')) return 'app';
          if (e.text.contains('打开了手机') ||
              e.text.contains('关闭了手机') ||
              e.text.contains('解锁了手机')) return 'screen';
          return '';
        }
        var i0 = 0;
        while (i0 < rawItems.length) {
          if (mergeKind(rawItems[i0]).isNotEmpty) {
            var j = i0;
            while (j + 1 < rawItems.length &&
                mergeKind(rawItems[j + 1]) == mergeKind(rawItems[i0])) { j++; }
            final last = rawItems[j];
            items.add(j > i0
                ? ChatItem(
                    last.mid.startsWith('appopen|')
                        ? last.text
                        : '${last.text}（已合并 ${j - i0} 条手机状态）',
                    mine: last.mine, time: last.time, isReport: true,
                    mid: last.mid, ts: last.ts)
                : last);
            i0 = j + 1;
          } else { items.add(rawItems[i0]); i0++; }
        }
        final lastMineTs = items.where((e) => e.mine && !e.isReport && e.ts > 0)
            .fold<int>(0, (a, e) => e.ts > a ? e.ts : a);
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
                      itemBuilder: (context, i) {
                        final item = items[items.length - 1 - i];
                        return _bubble(item,
                            showRead: item.mine && !item.isReport &&
                                item.ts == lastMineTs && lastMineTs > 0);
                      },
                    ),
            ),
            if (s.bound &&
                DateTime.now().millisecondsSinceEpoch - s.partnerTypingAt <
                    5000)
              Padding(
                padding: const EdgeInsets.only(left: 20, bottom: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('${s.displayTa} 正在输入…',
                      style: TextStyle(color: subInk, fontSize: 12)),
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
                      onChanged: (_) => s.sendTyping(),
                      onTap: s.sendReadReceipt,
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


class _InviteRedeemCard extends StatefulWidget {
  @override State<_InviteRedeemCard> createState() => _InviteRedeemCardState();
}
class _InviteRedeemCardState extends State<_InviteRedeemCard> {
  final _ctrl = TextEditingController();
  @override void dispose() { _ctrl.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => clayCard(color: blueSoft, child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('填好友的邀请码', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
      const SizedBox(height: 4),
      Text('被好友邀请下载的，填 TA 的邀请码（不是配对码），你得20积分、TA得50积分，只能填一次。', style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: TextField(controller: _ctrl, decoration: cuteInput('AIMELY-XXXXXX'))),
        const SizedBox(width: 10),
        CuteButton(onPressed: () async {
          final m = await Store.I.redeemInvite(_ctrl.text);
          if (context.mounted) toast(context, m);
        }, child: const Text('确认')),
      ]),
    ]));
}

// ---------- 活动中心 ----------
class DiscoverPage extends StatelessWidget {
  const DiscoverPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        final now = DateTime.now();
        final weekKey =
            '${now.year}-w${(now.difference(DateTime(now.year)).inDays / 7).floor()}';
        // (id, 标题, 说明, 奖励积分, 是否达成, 去完成, 是否情侣任务)
        // 情侣任务未绑定不可领取, 显示去绑定; 达成判定一律带 bound,
        // 防解绑后本地残留 (在一起日期/相册/小事) 误判达成
        final tasks = <(String, String, String, int, bool, VoidCallback, bool)>[
          ('daily-checkin-${s.todayKey}', '今日双人打卡', '今天签到后领取', 10,
              s.bound && s.checkedToday, () => push(context, const CheckinPage()), true),
          ('daily-vote-${s.todayKey}', '今天吃什么投票', '投出今天想吃的菜', 5,
              s.bound && s.myVoteToday.isNotEmpty, () => push(context, const FoodPage()), true),
          ('weekly-album-$weekKey', '本周传一张合照', '情侣相册有照片即可领取', 20,
              s.bound && s.album.isNotEmpty, () => push(context, const AlbumPage()), true),
          ('weekly-todo-$weekKey', '完成一件小事', '100件小事完成任意一件', 20,
              s.bound && s.todoDoneCount > 0, () => push(context, const TodoPage()), true),
          ('weekly-streak-$weekKey', '连续打卡满3天', '当前连续 ${s.coupleStreak} 天', 30,
              s.bound && s.coupleStreak >= 3, () => push(context, const CheckinPage()), true),
          ('weekend-watch-$weekKey', '周末一起看片', '周六周日打开一起看片后领取', 30,
              s.bound && now.weekday >= 6,
              () => push(context, WatchPage(me: s.displayMe, ta: s.displayTa,
                  defaultRoom: s.bound ? s.coupleCode : '')), true),
          ('anniversary-$weekKey', '纪念日活动', '设置在一起的日子', 20,
              s.bound && s.hasStartDay, () => push(context, const AnniversaryPage()), true),
          ('lottery-day-$weekKey', '周五抽奖日', '每周五领取50积分，在本页下方转盘抽一次', 50,
              now.weekday == 5, () {}, false),
        ];
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            pageTitle('活动中心', '打卡、任务、抽奖、兑换都在这里'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: [
                clayCard(color: yellowSoft,
                  onTap: () => push(context, const AchievementsPage()),
                  child: Row(children: [
                    const StickerIcon('trophy', size: 52),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('情侣成就', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
                      Text('已解锁 ${s.unlockedAchievementCount} / ${coupleTitleCatalog.length}，看看还差哪些',
                          style: TextStyle(color: subInk, fontSize: 12)),
                    ])),
                    const StickerIcon('chevron', size: 26, bare: true),
                  ])),
                const SizedBox(height: 14),
                if (s.showAnnouncements.isNotEmpty) ...[
                  clayCard(color: yellowSoft, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [StickerIcon('bell', size: 40), SizedBox(width: 8), Text('官方通知', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink))]),
                    for (final a in s.showAnnouncements) Padding(padding: const EdgeInsets.only(top: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${a['pinned'] == true ? '📌 ' : ''}${a['title']}', style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
                      Text('${a['body']}', style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
                    ])),
                  ])),
                  const SizedBox(height: 14),
                ],
                if (s.showOfficialTasks.isNotEmpty) ...[
                  clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [StickerIcon('ticket', size: 40), SizedBox(width: 8), Text('官方限时任务', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink))]),
                    for (final t in s.showOfficialTasks) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${t['title']}', style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
                        Text((t['points'] as num? ?? 0) > 0 ? '${t['descr']} · +${t['points']}积分' : '${t['descr']}', style: TextStyle(color: subInk, fontSize: 12)),
                      ])),
                      if (s.claimedTasks.contains('${t['id']}')) const CuteTag(Text('已领取'))
                      else if ((t['points'] as num? ?? 0) > 0) CuteButton(onPressed: () => s.claimTaskServer('${t['id']}', (t['points'] as num?)?.toInt() ?? 10).then((m) { if (context.mounted) toast(context, m); }), child: const Text('领取'))
                      else CuteButton(secondary: true, onPressed: () => push(context, const DouyinTaskPage()), child: const Text('去参与')),
                    ])),
                  ])),
                  const SizedBox(height: 14),
                ],
                _CheckinHomeCard(),
                const SizedBox(height: 14),
                clayCard(
                  color: purpleSoft,
                  onTap: () => push(context, const LotteryPage()),
                  child: Row(children: [
                    const StickerIcon('wheel', size: 58),
                    const SizedBox(width: 12),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('积分抽奖',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
                        Text('当前 ${s.points} 积分 · 50积分抽一次 · 抽奖次数 ${s.lotteryTickets}',
                            style: TextStyle(color: subInk, fontSize: 12)),
                      ],
                    )),
                    const StickerIcon('chevron', size: 26, bare: true),
                  ]),
                ),
                const SizedBox(height: 14),
                clayCard(color: pinkSoft, onTap: () => push(context, const CheckinPage()),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('365天挑战',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                    const SizedBox(height: 6),
                    Text('第${s.checkinCycle + 1}年 · 本轮 ${s.streakInCycle} / 365 天 · 累计 ${s.coupleCheckinDays} 天，满365天得520积分，之后自动开启新一轮',
                        style: TextStyle(color: subInk, fontSize: 12)),
                    const SizedBox(height: 10),
                    CuteProgressBar(value: s.streakInCycle / 365),
                  ])),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: clayCard(
                    onTap: () => push(context, const TodoPage()),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('100件小事',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: ink)),
                      const SizedBox(height: 6),
                      Text('已完成 ${s.todoDoneCount} / 100',
                          style: TextStyle(color: subInk, fontSize: 12)),
                      const SizedBox(height: 10),
                      CuteProgressBar(value: s.todoDoneCount / 100),
                    ]))),
                  const SizedBox(width: 12),
                  Expanded(child: clayCard(color: yellowSoft,
                    onTap: () => push(context, const AnniversaryPage()),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('纪念日活动',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: ink)),
                      const SizedBox(height: 6),
                      Text(s.showDays
                              ? '在一起 ${s.days} 天 · 下个纪念日还有 ${s.toAnniversary ?? 0} 天'
                              : '设置在一起的日子，倒数重要日子',
                          style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
                    ]))),
                ]),
                const SizedBox(height: 14),
                clayCard(color: greenSoft, child: Row(children: [
                  const StickerIcon('gift', size: 54),
                  const SizedBox(width: 12),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('邀请好友得积分',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                      Text('好友下载注册后输入你的邀请码，你得50积分、好友得20积分。邀请码和配对码是两个码，别弄混。',
                          style: TextStyle(color: subInk, fontSize: 12)),
                    ],
                  )),
                  CuteButton(
                    onPressed: () async {
                      await s.syncProfileServer();
                      await Clipboard.setData(ClipboardData(
                          text: '邀请你和我一起用 Aimely\n下载：$aimelyInviteUrl\n（打不开就复制链接到手机浏览器打开）\n注册后在活动中心输入邀请码：${s.inviteCode.isEmpty ? '登录后生成' : s.inviteCode}，我们都能得积分'));
                      if (context.mounted) toast(context, s.inviteCode.isEmpty ? '先登录生成邀请码' : '邀请文案已复制，好友填码后积分才到账');
                    },
                    child: const Text('复制邀请'),
                  ),
                ])),
                const SizedBox(height: 14),
                if (!s.inviteRedeemed) ...[
                  _InviteRedeemCard(),
                  const SizedBox(height: 14),
                ],
                clayCard(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('限时任务',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                    const SizedBox(height: 4),
                    Text('每日任务零点刷新，每周任务周一刷新',
                        style: TextStyle(color: subInk, fontSize: 12)),
                    const SizedBox(height: 12),
                    for (final t in tasks)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(children: [
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.$2,
                                  style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
                              Text('${t.$3} · +${t.$4}积分',
                                  style: TextStyle(color: subInk, fontSize: 12)),
                            ],
                          )),
                          if (t.$7 && !s.bound)
                            CuteButton(
                              secondary: true,
                              onPressed: () =>
                                  push(context, const BindPage()),
                              child: const Text('去绑定'),
                            )
                          else if (s.claimedTasks.contains(t.$1))
                            const CuteTag(Text('已领取'))
                          else if (t.$5)
                            CuteButton(
                              onPressed: () => s.claimTaskServer(t.$1, t.$4).then((m) { if (context.mounted) toast(context, m); }),
                              child: const Text('领取'),
                            )
                          else
                            CuteButton(
                              secondary: true,
                              onPressed: t.$6,
                              child: const Text('去完成'),
                            ),
                        ]),
                      ),
                  ],
                )),
                const SizedBox(height: 14),
                clayCard(color: yellowSoft, child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('积分兑换 · 当前 ${s.points} 积分',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                    const SizedBox(height: 12),
                    _exchange(context, '抽奖次数 ×1', '30 积分 · 比直接抽省20积分',
                        () => s.exchangeServer('lottery').then((m) { if (context.mounted) toast(context, m); })),
                    _exchange(context, '补签卡 ×1', '50 积分 · 立即到账',
                        () => s.exchangeServer('makeup').then((m) { if (context.mounted) toast(context, m); })),
                    _exchange(context, 'Aimely Plus 30天', '520 积分 · 兑换后立即开通，两个人一起生效',
                        () => s.exchangeServer('month').then((m) { if (context.mounted) toast(context, m); })),
                    Text('积分仅限 Aimely 内使用。',
                        style: TextStyle(color: subInk, fontSize: 12)),
                  ],
                )),
                const SizedBox(height: 14),
                Row(children: [
                  _mini(context, Icons.restaurant_outlined, '吃什么', yellowSoft, yellow,
                      () => push(context, const FoodPage())),
                  _mini(context, Icons.favorite_border, '心动日常', pinkSoft, pink,
                      () => push(context, const DailyPage())),
                  _mini(context, Icons.movie_outlined, '一起看片', purpleSoft, purple,
                      () => push(context, WatchPage(
                            me: s.displayMe, ta: s.displayTa,
                            defaultRoom: s.bound ? s.coupleCode : ''))),
                  _mini(context, Icons.favorite, '纪念日', pinkSoft, pink,
                      () => push(context, const AnniversaryPage())),
                  _mini(context, Icons.wb_sunny_outlined, '异地天气', yellowSoft, yellow,
                      () => push(context, const WeatherPage())),
                ]),
              ]),
            ),
          ],
        );
      },
    );
  }

  Widget _exchange(BuildContext context, String title, String sub, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
              Text(sub, style: TextStyle(color: subInk, fontSize: 12)),
            ],
          )),
          CuteButton(onPressed: onTap, child: const Text('兑换')),
        ]),
      );

  Widget _mini(BuildContext context, IconData icon, String title, Color bg,
          Color fg, VoidCallback onTap) =>
      Expanded(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: clayCard(color: bg, onTap: onTap,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
          child: Column(children: [
            StickerIcon(stickerKindFor(icon), size: 40, bare: true),
            const SizedBox(height: 5),
            Text(title, maxLines: 1,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: ink)),
          ])),
      ));
}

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
                  Text('纠结的时候交给命运', style: TextStyle(color: subInk)),
                  const SizedBox(height: 12),
                  AnimatedScale(
                    scale: rolling ? 1.12 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: Text(
                      current,
                      style: TextStyle(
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
            Text(
              '菜单投票（每人每天1票，可改票）',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
            ),
            const SizedBox(height: 10),
            for (final d in dishes.take(6)) _voteRow(d),
            const SizedBox(height: 16),
            clayCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '我做的菜 / 外卖清单',
                    style: TextStyle(fontWeight: FontWeight.w700, color: ink),
                  ),
                  const SizedBox(height: 8),
                  Text(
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
    final s = Store.I;
    final v = s.voteCount(dish);
    final mine = s.myVoteToday == dish;
    final partners = s.partnerVoteToday == dish;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: clayCard(
        color: mine ? yellowSoft : null,
        onTap: () => toast(context, s.castVote(dish)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(dish,
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                              color: ink)),
                      if (mine) ...[
                        const SizedBox(width: 8),
                        const CuteTag(Text('我投的')),
                      ],
                      if (partners) ...[
                        const SizedBox(width: 8),
                        const CuteTag(Text('Ta投的')),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  CuteProgressBar(value: v / 2, color: yellow),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Text(
              '$v 票',
              style: TextStyle(
                  color: subInk, fontSize: 12, height: 1.3),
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
                            Store.I.showDays
                                ? '在一起 ${Store.I.days} 天'
                                : '心动日常',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: ink,
                            ),
                          ),
                          Text(
                            '恋爱清单完成 $done/${tasks.length}',
                            style: TextStyle(color: subInk),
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
                            Text('$_hearts', style: TextStyle(color: subInk)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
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
                    const StickerIcon('rings', size: 104),
                    const SizedBox(height: 8),
                    Text(
                      s.bound
                          ? '${s.displayMe} 和 ${s.displayTa}'
                          : '还没绑定另一半',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: ink),
                    ),
                    if (s.showDays) ...[
                      CountUp(
                        s.days,
                        suffix: ' 天',
                        style: TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w900,
                          color: ink,
                        ),
                      ),
                      Text(
                        '在一起的日子：${s.startDay!.year}-${s.startDay!.month}-${s.startDay!.day}',
                        style: TextStyle(color: subInk),
                      ),
                    ] else ...[
                      const SizedBox(height: 10),
                      Text('还没设置在一起的日子',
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
              if (s.showDays)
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
                  for (final k in ['纪念日每天提醒', '纪念日前7天提醒', '纪念日前3天提醒', '纪念日前1天提醒', '开屏显示天数'])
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
    final bg = Paint()..color = greenSoft;
    canvas.drawRect(Offset.zero & size, bg);
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, size.height * 0.7), Offset(size.width, size.height * 0.35), road);
    canvas.drawLine(Offset(size.width * 0.25, 0), Offset(size.width * 0.55, size.height), road);
    canvas.drawLine(Offset(0, size.height * 0.25), Offset(size.width * 0.8, size.height * 0.9), road);
    final river = Paint()
      ..color = blueSoft
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(-10, size.height * 0.15)
      ..quadraticBezierTo(size.width * 0.4, size.height * 0.45, size.width + 10, size.height * 0.2);
    canvas.drawPath(path, river);
    final park = Paint()..color = cuteGreenSoft;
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
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true; // 跟主题重绘
}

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
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: Store.I,
                      builder: (context, _) => AmapMapView(
                        markers: [
                          if (Store.I.myLat != null)
                            AmapMarker(
                                lat: Store.I.myLat!,
                                lng: Store.I.myLng!,
                                title: Store.I.displayMe,
                                hue: 210),
                          if (Store.I.partnerLat != null)
                            AmapMarker(
                                lat: Store.I.partnerLat!,
                                lng: Store.I.partnerLng!,
                                title: Store.I.displayTa,
                                hue: 330),
                        ],
                        fallback: CustomPaint(painter: _MapPainter()),
                      ),
                    ),
                  ),
                  // 不再在地图中央叠「暂无位置」文字: 未同意高德隐私时
                  // 中央是同意卡, 两层文字会重叠 (v1.5.23 真机 bug)。
                  // 无位置状态由顶部胶囊 + 下方卡片说明。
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
                          style: TextStyle(fontWeight: FontWeight.w700, color: ink),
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
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
                ),
                const SizedBox(height: 6),
                Text(
                  '电量 ${Store.I.partnerBattery ?? '--'}%${Store.I.partnerCharging ? ' 充电中' : ''} · 网络：${Store.I.partnerNetworkLabel}\n${Store.I.partnerStatusFreshLabel}',
                  style: TextStyle(color: subInk),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: CuteButton(
                        onPressed: () async {
                          final st = Store.I;
                          if (st.partnerLat == null) {
                            toast(context, '还没收到对方位置：双方绑定并在隐私与权限开定位后自动同步');
                            return;
                          }
                          // 真调起地图导航: 高德→百度→系统地图→网页地图→复制坐标
                          // 旧版只发 geo: 且没指定外部打开, 多数手机点了没反应
                          final lat = st.partnerLat!, lng = st.partnerLng!;
                          final name = Uri.encodeComponent(st.displayTa);
                          final candidates = [
                            'androidamap://navi?sourceApplication=Aimely&lat=$lat&lon=$lng&dev=1&style=2',
                            'baidumap://map/direction?destination=latlng:$lat,$lng|name:$name&coord_type=wgs84&mode=driving',
                            'geo:$lat,$lng?q=$lat,$lng($name)',
                            'https://uri.amap.com/navigation?to=$lng,$lat,$name&mode=car&coordinate=wgs84&callnative=1',
                          ];
                          var opened = false;
                          for (final c in candidates) {
                            try {
                              if (await launchUrl(Uri.parse(c),
                                  mode: LaunchMode.externalApplication)) {
                                opened = true;
                                break;
                              }
                            } catch (_) {}
                          }
                          if (!opened) {
                            await Clipboard.setData(
                                ClipboardData(text: '$lat,$lng'));
                            if (context.mounted) {
                              toast(context, '没找到地图应用，坐标已复制：$lat,$lng');
                            }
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
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: CuteButton(
                    secondary: true,
                    onPressed: () => callPartner(context),
                    icon: 'sos',
                    child: Text(Store.I.partnerPhone.trim().isEmpty
                        ? '紧急联系 · 先填 Ta 手机号'
                        : '紧急联系 · 一键拨打 Ta'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '说明：地图为高德地图，双方同意定位共享后位置与距离实时同步，标记点按国内坐标校准；轨迹点在「定位轨迹」页看，点「去找 Ta」用系统地图导航。',
            style: TextStyle(color: subInk, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class TrackPage extends StatefulWidget {
  const TrackPage({super.key});
  @override
  State<TrackPage> createState() => _TrackPageState();
}

class _TrackPageState extends State<TrackPage> {
  int _dayOffset = 0; // 0今天, 1昨天...
  int _replay = 0;

  String _hhmm(int ts) {
    final t = DateTime.fromMillisecondsSinceEpoch(ts);
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '定位轨迹',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          if (!s.isMember && _dayOffset > 0) _dayOffset = 0;
          final selDay = DateTime.now().subtract(Duration(days: _dayOffset));
          final selKey =
              '${selDay.year}-${selDay.month.toString().padLeft(2, '0')}-${selDay.day.toString().padLeft(2, '0')}';
          final pts = s.partnerTrack
              .where((e) => e['day'] == selKey)
              .toList()
            ..sort((a, b) => (a['ts'] as num).compareTo(b['ts'] as num));
          final myPts = s.myTrack.where((e) => e['day'] == selKey).length;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: blueSoft,
                child: Column(
                  children: [
                    const StickerIcon('route', size: 72),
                    const SizedBox(height: 10),
                    Text(
                      !s.bound
                          ? '还没绑定另一半'
                          : (pts.isEmpty
                              ? '今天还没有收到对方轨迹'
                              : '对方${_dayOffset == 0 ? '今天' : selKey} ${pts.length} 个轨迹点'),
                      style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: ink),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '双方在双人绑定页同意「定位共享」并开定位权限后，位置点会真记录、真同步到这里。我今天已记录 $myPts 个点。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: subInk, height: 1.6),
                    ),
                    const SizedBox(height: 14),
                    CuteButton(
                      onPressed: () => push(context,
                          s.bound ? const AuthPage() : const BindPage()),
                      icon: s.bound ? 'shield' : 'linkPair',
                      child: Text(s.bound ? '去隐私与权限开定位' : '去双人绑定'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              clayCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('近 7 天轨迹回放',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                    const SizedBox(height: 4),
                    Text(s.isMember ? 'Aimely Plus 已解锁 7 天回放' : '普通用户可看今天，Aimely Plus 解锁近 7 天',
                        style: TextStyle(color: subInk, fontSize: 12)),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (var i = 0; i < 7; i++)
                        CuteButton(
                          secondary: _dayOffset != i,
                          onPressed: () {
                            if (i > 0 && !s.isMember) {
                              toast(context, '近 7 天轨迹回放是 Aimely Plus 权益');
                              push(context, const MemberPage());
                              return;
                            }
                            setState(() { _dayOffset = i; _replay = 0; });
                          },
                          child: Text(i == 0 ? '今天' : i == 1 ? '昨天' : '$i 天前${s.isMember ? '' : ' 🔒'}'),
                        ),
                    ]),
                    if (pts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text('回放进度 ${_replay.clamp(0, pts.length - 1) + 1} / ${pts.length} · ${_hhmm((pts[_replay.clamp(0, pts.length - 1)]['ts'] as num).toInt())}',
                          style: TextStyle(color: subInk, fontSize: 12)),
                      Slider(
                        value: _replay.clamp(0, pts.length - 1).toDouble(),
                        min: 0,
                        max: (pts.length - 1).toDouble(),
                        divisions: pts.length > 1 ? pts.length - 1 : null,
                        onChanged: (v) => setState(() => _replay = v.round()),
                      ),
                    ],
                  ],
                ),
              ),
              if (pts.isNotEmpty) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: SizedBox(
                    height: 300,
                    child: AmapMapView(
                      markers: [
                        AmapMarker(
                            lat: (pts[_replay.clamp(0, pts.length - 1)]['lat'] as num)
                                .toDouble(),
                            lng: (pts[_replay.clamp(0, pts.length - 1)]['lng'] as num)
                                .toDouble(),
                            title:
                                '${s.displayTa} ${_hhmm((pts[_replay.clamp(0, pts.length - 1)]['ts'] as num).toInt())}',
                            hue: 330),
                      ],
                      polyline: [
                        for (final e in pts)
                          ((e['lat'] as num).toDouble(),
                              (e['lng'] as num).toDouble())
                      ],
                      fallback: CustomPaint(painter: _MapPainter()),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              clayCard(
                child: Row(
                  children: [
                    CuteRing(
                      value: ((s.partnerSteps ?? 0) / 8000).clamp(0, 1),
                      size: 96,
                      color: green,
                      child: Text(
                        '${s.partnerSteps ?? '--'}\n步',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontWeight: FontWeight.w800, color: ink),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('今日步数',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                  fontSize: 16)),
                          const SizedBox(height: 4),
                          Text(
                            '我 ${s.mySteps ?? '--'} 步 · 对方 ${s.partnerSteps ?? '--'} 步'
                            '${s.partnerWeather.isNotEmpty ? ' · 对方天气 ${s.partnerWeather}' : ''}'
                            '${s.myWeather.isNotEmpty ? ' · 我这边 ${s.myWeather}' : ''}',
                            style: TextStyle(color: subInk, height: 1.5),
                          ),
                          const SizedBox(height: 8),
                          CuteButton(
                            secondary: true,
                            onPressed: () async {
                              await s.requestStepsPermission();
                              await s.refreshMyStatus();
                              if (context.mounted) {
                                toast(context, s.mySteps != null
                                    ? '步数已读取：${s.mySteps} 步'
                                    : '没读到步数，检查运动权限或本机有没有计步传感器');
                              }
                            },
                            child: const Text('开启步数读取'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (pts.isNotEmpty) ...[
                const SizedBox(height: 14),
                clayCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('对方轨迹点 · $selKey',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      const SizedBox(height: 10),
                      for (final e in pts.reversed.take(30))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(children: [
                            const StickerIcon('pin', size: 28, bare: true),
                            const SizedBox(width: 8),
                            Text(_hhmm(e['ts'] as int),
                                style: TextStyle(
                                    fontWeight: FontWeight.w800, color: ink)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '${(e['lat'] as num).toStringAsFixed(4)}, ${(e['lng'] as num).toStringAsFixed(4)}',
                                style: TextStyle(color: subInk),
                              ),
                            ),
                            TextButton(
                              onPressed: () => launchUrl(
                                  Uri.parse(
                                      'geo:${e['lat']},${e['lng']}?q=${e['lat']},${e['lng']}'),
                                  mode: LaunchMode.externalApplication),
                              child: const Text('地图看'),
                            ),
                          ]),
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
    // 进绑定页先查服务端: 对方可能已经绑了, 别还显示等待确认
    Store.I.checkBindingStatus();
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

  String _inviteText(Store s) =>
      '邀请你和我一起用 Aimely\n下载：$aimelyInviteUrl\n（打不开就复制链接到手机浏览器打开）\n配对码：${s.myCode}（装好后在双人绑定输入，24小时内有效）';

  /// 解除绑定挽留弹窗: 先晒一起走过的日子, 再二次长按确认
  Future<void> _confirmUnbind(BuildContext context, Store s) async {
    final daysText = s.showDays ? '${s.days} 天' : '还没设置天数';
    final go = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: Store.I.appBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        title: Row(
          children: [
            StickerIcon('brokenHeart', size: 44),
            SizedBox(width: 10),
            Expanded(
              child: Text('真的要解除绑定吗？',
                  style: TextStyle(
                      fontWeight: FontWeight.w900, color: ink)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                '你们已经一起走过这么多啦，${s.displayTa} 会舍不得的。',
                style: TextStyle(color: subInk, height: 1.6)),
            const SizedBox(height: 14),
            _unbindStat('已恋爱', daysText),
            _unbindStat('一起完成', '${s.todoDoneCount} 件事'),
            _unbindStat('双人打卡', '${s.coupleCheckinDays} 天'),
            _unbindStat('相册照片', '${s.album.length} 张'),
            _unbindStat('当前积分', '${s.points} 分'),
            const SizedBox(height: 14),
            Text(
                '解除后积分会清空，聊天、报备、相册、日记、100件小事等情侣空间数据会从本机清除，同步断开。要不再想想？',
                style: TextStyle(color: subInk, height: 1.6, fontSize: 13)),
          ],
        ),
        actions: [
          CuteButton(
            secondary: true,
            onPressed: () => Navigator.of(dctx).pop(true),
            child: const Text('还是解除'),
          ),
          CuteButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            icon: 'hug',
            child: const Text('我再想想'),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    // 二次确认: 必须长按按钮才真的解除, 防误触
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: Store.I.appBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        title: Text('最后确认一下',
            style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
        content: Text(
            '长按下面「长按解除绑定」按钮才会真的解除。解除后积分清空、情侣成就失效、情侣空间数据清除、双人同步断开，重新绑定需要对方再次输入配对码确认。',
            style: TextStyle(color: subInk, height: 1.6)),
        actions: [
          CuteButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            icon: 'hug',
            child: const Text('我再想想'),
          ),
          GestureDetector(
            onLongPress: () => Navigator.of(dctx).pop(true),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: ink.withValues(alpha: 0.55), width: 1.6),
              ),
              child: Text('长按解除绑定',
                  style: TextStyle(
                      color: subInk, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      s.unbind();
      Supabase.instance.client.rpc('unbind_pair_code').catchError((_) => null);
      toast(context, '已解除绑定，积分与情侣空间数据已清空');
    }
  }

  Widget _unbindStat(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            StickerIcon(const ['calendar', 'target', 'stamp', 'photo', 'coin'][label.hashCode.abs() % 5], size: 28, bare: true),
            const SizedBox(width: 8),
            Expanded(
                child: Text(label, style: TextStyle(color: subInk))),
            Text(value,
                style: TextStyle(
                    fontWeight: FontWeight.w900, color: ink)),
          ],
        ),
      );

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
              if (s.pendingBind) ...[
                clayCard(
                  color: blueSoft,
                  child: Column(
                    children: [
                      const StickerIcon('hourglass', size: 64),
                      const SizedBox(height: 8),
                      Text('等待对方确认绑定',
                          style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      const SizedBox(height: 6),
                      Text(
                          '配对码 ${s.coupleCode}。对方在自己的手机输入这个码并打开 Aimely 后，这里自动变成已绑定。在此之前不算绑定成功，也不会显示对方的名字和天数。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: subInk, height: 1.6)),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CuteButton(
                            onPressed: () async {
                              final ok = await s.checkBindingStatus();
                              if (context.mounted) {
                                toast(context,
                                    ok ? '绑定成功，你们的小空间开通啦' : '对方还没绑定成功，再等等');
                              }
                            },
                            icon: 'linkPair',
                            child: const Text('刷新绑定状态'),
                          ),
                          const SizedBox(width: 10),
                          CuteButton(
                            secondary: true,
                            onPressed: () => s.cancelPendingBind(),
                            child: const Text('取消等待'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (!s.bound) ...[
                clayCard(
                  color: yellowSoft,
                  child: Column(
                    children: [
                      Text('我的配对码（随机生成）',
                          style: TextStyle(color: subInk)),
                      const SizedBox(height: 8),
                      Text(
                        s.myCode,
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 6,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('把这个 6 位码发给另一半，对方输入即可绑定\n${s.myCodeExpiryLabel}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: s.myCodeExpired ? pink : subInk)),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CuteButton(
                            secondary: true,
                            onPressed: () async {
                              s.regenerateMyCode();
                              final err = await s.registerMyCode();
                              if (err != null && context.mounted) {
                                toast(context, err);
                              }
                            },
                            icon: 'dice',
                            child: Text(s.myCodeExpired ? '重新生成' : '换一个'),
                          ),
                          const SizedBox(width: 10),
                          CuteButton(
                            secondary: true,
                            onPressed: () async {
                              final err = await s.registerMyCode();
                              if (err != null) {
                                if (context.mounted) toast(context, err);
                                return;
                              }
                              s.bindWithMyCode();
                              await Clipboard.setData(
                                  ClipboardData(text: _inviteText(s)));
                              if (context.mounted) {
                                toast(context,
                                    '邀请文案已复制，发给 Ta 吧。对方输入配对码并打开 App 后才算绑定成功');
                              }
                            },
                            icon: 'share',
                            child: const Text('复制邀请'),
                          ),

                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                          '复制后发给 Ta，对方装好输入配对码即可绑定。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: subInk, fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                clayCard(
                  color: pinkSoft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('输入 Ta 的配对码',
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
                            onPressed: () async {
                              final msg =
                                  await s.bindWithCodeServer(_codeCtrl.text);
                              if (context.mounted) toast(context, msg);
                            },
                            icon: 'linkPair',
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
                          style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      const SizedBox(height: 4),
                      Text('情侣码 ${s.coupleCode} · ${s.partnerOnline ? '对方在线' : '等对方打开 App'}',
                          style: TextStyle(color: subInk)),
                      const SizedBox(height: 4),
                      Text(s.syncStatusLabel,
                          style: TextStyle(
                              color: subInk, fontSize: 12)),
                      const SizedBox(height: 4),
                      Text('对方网络：${s.partnerNetworkLabel}',
                          style: TextStyle(color: subInk)),
                      Text(
                          '我是${s.myGenderLabel} · Ta 是${s.partnerGenderLabel}${s.partnerCallMe.isNotEmpty ? ' · Ta 称呼你为「${s.partnerCallMe}」' : ''}',
                          style: TextStyle(color: subInk)),
                      const SizedBox(height: 6),
                      Text('一起看片、报备、定位都会用这个码自动配对，不用再输房间码',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: subInk, fontSize: 12)),
                      const SizedBox(height: 14),
                      CuteButton(
                        secondary: true,
                        onPressed: () => _confirmUnbind(context, s),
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
                    Text('我们的名字、身份与称呼',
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
                    Text('我的身份',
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
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: CuteButton(
                        secondary: true,
                        onPressed: () {
                          final typed = _phoneCtrl.text.trim();
                          if (typed.isNotEmpty) {
                            s.update(() => s.partnerPhone = typed);
                          }
                          callPartner(context);
                        },
                        icon: 'sos',
                        child: const Text('紧急联系 · 一键拨打 Ta'),
                      ),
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
                          s.publishAvatar();
                          s.publishTodoState();
                          SyncService.I.publishStatus();
                        }
                        toast(context, '已保存');
                      },
                      icon: 'save',
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '权限同意（双方都同意才生效）',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink),
              ),
              const SizedBox(height: 6),
              Text(
                '打开开关会给对方发请求，对方弹窗同意后才生效；任何一方关掉立即失效。',
                style: TextStyle(color: subInk, fontSize: 12, height: 1.5),
              ),
              const SizedBox(height: 10),
              CuteGroup(
                children: [
                  for (final k in Store.consentKeys)
                    CuteListTile(
                      title: Text(k),
                      subtitle: Text('${Store.consentDesc[k] ?? ''}\n${s.consentLabel(k)}'),
                      trailing: CuteSwitch(
                        value: s.toggles[k] ?? false,
                        onChanged: (v) {
                          s.setConsent(k, v);
                          toast(
                              context,
                              v
                                  ? (s.bound
                                      ? '已发送请求，等对方同意'
                                      : '已记录你的同意，绑定后对方确认才生效')
                                  : '已关闭，立即失效并同步给对方');
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              CuteButton(
                onPressed: () => push(context, const AuthPage()),
                icon: 'shield',
                child: const Text('去隐私与权限开系统权限'),
              ),
              const SizedBox(height: 12),
              Text(
                '定位、报备都需双方主动授权，随时可关。配对码别告诉外人。',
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


// ---------- 全跑通: App使用统计/通话记录 ----------

bool _looksLikePkg(String v) =>
    RegExp(r'^[a-zA-Z][\w]*(\.[a-zA-Z][\w]*)+$').hasMatch(v);
String _appDisplayName(Map<String, dynamic> a,
    [Map<String, String> resolved = const {}]) {
  final name = '${a['name'] ?? ''}';
  final pkg = '${a['pkg'] ?? ''}';
  // 发送端已用 PackageManager 查好真实应用名随统计同步, 接收端照显示;
  // 对方旧版只同步了包名时, 用本机系统动态查询补名(见 _ensureLabels)。
  if (resolved[pkg] != null && !_looksLikePkg(resolved[pkg]!)) {
    return resolved[pkg]!;
  }
  if (name.isNotEmpty && name != pkg && !_looksLikePkg(name)) return name;
  return '其他应用'; // 实在认不出也不把英文包名甩给用户
}
String _fmtMinutes(num? v) {
  final m = (v ?? 0).toDouble();
  if (m < 1) return '不到1分钟';
  if (m < 60) return '${m.toStringAsFixed(m == m.roundToDouble() ? 0 : 1)} 分钟';
  final h = m ~/ 60;
  final rest = (m - h * 60).round();
  return rest == 0 ? '$h 小时' : '$h 小时 $rest 分钟';
}
String _fmtClock(int ms) {
  if (ms <= 0) return '--:--';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class UsageStatsPage extends StatefulWidget {
  const UsageStatsPage({super.key});
  @override
  State<UsageStatsPage> createState() => _UsageStatsPageState();
}

class _UsageStatsPageState extends State<UsageStatsPage> {
  final _resolvedLabels = <String, String>{};
  final _requestedLabels = <String>{};

  void _ensureLabels(List<Map<String, dynamic>> rows) {
    final unknown = <String>{
      for (final a in rows)
        if ('${a['pkg'] ?? ''}'.isNotEmpty &&
            (_looksLikePkg('${a['name'] ?? ''}') ||
                '${a['name'] ?? ''}' == '${a['pkg']}'))
          '${a['pkg']}',
    }.difference(_requestedLabels);
    if (unknown.isEmpty) return;
    _requestedLabels.addAll(unknown);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final labels = await DeviceBridge.appLabels(unknown.toList());
      if (!mounted || labels.isEmpty) return;
      setState(() => _resolvedLabels.addAll(labels));
    });
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'App 使用统计',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          // 接收端封顶兜底(对方旧版数据): 单应用/总时长不超过今天已流逝
          // 时间且<=24h; 有时长却0次的修正为至少1次。不造假, 只截断不可能值。
          final now = DateTime.now();
          final elapsedMin = min(1440.0,
              now.hour * 60.0 + now.minute + now.second / 60.0);
          final apps = (s.partnerUsage['apps'] as List? ?? [])
              .whereType<Map>()
              .map((e) {
                final a = Map<String, dynamic>.from(e);
                final mins = (((a['minutes'] as num?) ?? 0).toDouble())
                    .clamp(0.0, elapsedMin);
                a['minutes'] = mins;
                final cnt = ((a['count'] as num?) ?? 0).toInt();
                a['count'] = mins >= 1 && cnt < 1 ? 1 : cnt;
                return a;
              })
              .toList()
            ..sort((a, b) => ((b['minutes'] as num?) ?? 0)
                .compareTo((a['minutes'] as num?) ?? 0));
          final timeline = (s.partnerUsage['timeline'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          final sessions = timeline.where((t) => t['start'] != null).toList();
          _ensureLabels([...apps, ...sessions]);
          final sumMin =
              apps.fold<num>(0, (a, e) => a + ((e['minutes'] as num?) ?? 0));
          final totalMin = min(
              elapsedMin,
              ((s.partnerUsage['totalMinutes'] as num?) ?? sumMin)
                  .toDouble());
          final oldUsageData =
              apps.isNotEmpty && s.partnerUsage['usageVersion'] != 2;
          final maxMin = apps.fold<double>(
              1, (a, e) => max(a, ((e['minutes'] as num?) ?? 0).toDouble()));
          final memberGate = !s.isMember;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                memberGate
                    ? 'App使用统计与通话记录是 Aimely Plus 专属，双方同意后同步真实数据。'
                    : s.consentEffective('App使用统计')
                        ? '${s.displayTa} 当日使用过的 App（真实同步）'
                        : '双方在双人绑定页同意「App使用统计」并授权使用情况访问后同步',
                style: TextStyle(color: subInk, height: 1.5),
              ),
              if (oldUsageData) ...[
                const SizedBox(height: 8),
                Text('对方还是旧版，时长可能不准；两台都更新到最新版后按真实前台时间统计。',
                    style: TextStyle(color: subInk, fontSize: 12, height: 1.4)),
              ],
              if (memberGate) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CuteButton(
                    onPressed: () => push(context, const MemberPage()),
                    icon: 'crown',
                    child: const Text('开通 Aimely Plus，两个人一起生效'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (apps.isNotEmpty) ...[
                Row(children: [
                  Expanded(child: clayCard(
                    color: pinkSoft,
                    child: Column(children: [
                      Text(_fmtMinutes(totalMin),
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
                      Text('今日总时长', style: TextStyle(color: subInk, fontSize: 12)),
                    ]),
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: clayCard(
                    color: yellowSoft,
                    child: Column(children: [
                      Text(_appDisplayName(apps.first, _resolvedLabels),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
                      Text('用得最久', style: TextStyle(color: subInk, fontSize: 12)),
                    ]),
                  )),
                ]),
                const SizedBox(height: 12),
              ],
              if (apps.isEmpty)
                clayCard(child: const Text('还没有收到对方使用统计，等对方打开 App 同步'))
              else
                clayCard(
                  child: Column(
                    children: [
                      for (final a in apps.take(15))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(
                                        '${_appDisplayName(a, _resolvedLabels)} 使用 ${a['count']} 次')),
                                Text(_fmtMinutes(a['minutes'] as num?),
                                    style: TextStyle(color: subInk)),
                              ]),
                              const SizedBox(height: 4),
                              LinearProgressIndicator(
                                value: (((a['minutes'] as num?) ?? 0).toDouble()) / maxMin,
                                minHeight: 8,
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Text('活动记录',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 8),
              if (sessions.isEmpty)
                clayCard(child: const Text('暂无活动时间线，对方更新到最新版后按打开时间逐条同步'))
              else
                clayCard(
                  child: Column(
                    children: [
                      for (var i = 0; i < sessions.length; i++) ...[
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(
                            width: 52,
                            child: Text(_fmtClock((sessions[i]['start'] as num?)?.toInt() ?? 0),
                                style: TextStyle(
                                    color: subInk, fontWeight: FontWeight.w800)),
                          ),
                          Column(children: [
                            Container(
                              width: 12, height: 12,
                              decoration: BoxDecoration(
                                  color: pink, shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2)),
                            ),
                            if (i < sessions.length - 1)
                              Container(width: 2, height: 34, color: pinkSoft),
                          ]),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_appDisplayName(sessions[i], _resolvedLabels),
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900, color: ink)),
                                Text(
                                    '${_fmtClock((sessions[i]['start'] as num?)?.toInt() ?? 0)}–${_fmtClock((sessions[i]['end'] as num?)?.toInt() ?? 0)} · ${_fmtMinutes(sessions[i]['minutes'] as num?)}',
                                    style: TextStyle(color: subInk, fontSize: 12)),
                                const SizedBox(height: 14),
                              ],
                            ),
                          ),
                        ]),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Text('通话记录',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 8),
              if (!s.consentEffective('通话记录'))
                clayCard(
                    child: Text(memberGate
                        ? '通话记录是 Aimely Plus 专属；开通并双方同意后同步，备注名+尾号显示，无备注全部号码'
                        : '双方同意「通话记录」并授权后同步，备注名+尾号显示，无备注全部号码'))
              else if (s.partnerCalls.isEmpty)
                clayCard(child: const Text('还没有收到对方通话记录'))
              else
                for (final c in s.partnerCalls.take(20))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: clayCard(
                      child: Row(children: [
                        const StickerIcon('phone', size: 40, bare: true),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                [
                                  if ('${c['name'] ?? ''}'.isNotEmpty) '${c['name']}',
                                  '${c['number'] ?? (c['tail'] != null ? '尾号 ${c['tail']}' : '')}',
                                ].join(' · '),
                                style: TextStyle(
                                    fontWeight: FontWeight.w900, color: ink),
                              ),
                              Text(
                                '${c['type'] == 'outgoing' ? '去电' : c['type'] == 'missed' ? '未接' : c['type'] == 'rejected' ? '拒接' : '来电'}'
                                '${(c['at'] as num?) != null && (c['at'] as num).toInt() > 0 ? ' · ${_fmtClock((c['at'] as num).toInt())}' : ''}'
                                ' · ${c['duration'] ?? 0} 秒',
                                style: TextStyle(color: subInk, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ]),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

// ---------- 全跑通: 定位提醒 ----------
class GeofencePage extends StatefulWidget {
  const GeofencePage({super.key});
  @override
  State<GeofencePage> createState() => _GeofencePageState();
}

class _GeofencePageState extends State<GeofencePage> {
  final _name = TextEditingController();
  double _radius = 500;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '定位提醒',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(s.consentEffective('定位共享')
                      ? '添加地点后，到达或离开提醒范围，你们都会在消息里收到通知。现在就在范围内也会立即通知一次。'
                      : '添加地点后，到达或离开提醒范围会通知。双方先同意「定位共享」，通知才会发给对方。',
                  style: TextStyle(color: subInk, height: 1.5)),
              const SizedBox(height: 12),
              clayCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                        controller: _name,
                        decoration: cuteInput('地点备注，如：家 / 公司')),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, children: [
                      for (final r in [200.0, 500.0, 800.0, 1000.0])
                        ChoiceChip(
                          label: Text(r >= 1000 ? '1km' : '${r.toInt()}m'),
                          selected: _radius == r,
                          onSelected: (_) => setState(() => _radius = r),
                        ),
                    ]),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: CuteButton(
                        onPressed: () async {
                          // 有缓存位置秒加; 没有才等一次定位刷新
                          var msg = s.addGeofenceHere(_name.text, _radius);
                          if (msg == null) {
                            toast(context, '正在读本机位置…');
                            await s.refreshMyStatus();
                            msg = s.addGeofenceHere(_name.text, _radius);
                          }
                          if (msg == null) {
                            if (context.mounted) {
                              toast(context, '还没读到本机位置，先开定位权限');
                            }
                            return;
                          }
                          _name.clear();
                          if (context.mounted) toast(context, msg);
                        },
                        child: const Text('以当前位置添加提醒'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              for (final g in s.geofences)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: clayCard(
                    child: Row(children: [
                      Expanded(
                        child: Text(
                            '${g['name']} · 提醒范围 ${((g['radius'] as num?)?.toInt() ?? 500) >= 1000 ? '1km' : '${(g['radius'] as num?)?.toInt()}m'}'),
                      ),
                      Switch(
                        value: g['enabled'] != false,
                        onChanged: (v) {
                          g['enabled'] = v;
                          s.publishGeofences();
                        },
                      ),
                      IconButton(
                        tooltip: '删除提醒',
                        icon: const StickerIcon('trash', size: 40),
                        onPressed: () => s.deleteGeofence(g),
                      ),
                    ]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ---------- 全跑通: 远程守护 ----------
class RemoteGuardPage extends StatefulWidget {
  const RemoteGuardPage({super.key});
  @override
  State<RemoteGuardPage> createState() => _RemoteGuardPageState();
}

class _RemoteGuardPageState extends State<RemoteGuardPage> {
  @override
  void initState() {
    super.initState();
    // 进页先拉服务端最新同意状态, 对方刚同意不用等每分钟同步
    Store.I.syncConsentServer();
  }

  bool _recording = false;
  bool _pressing = false;
  int _recordSecs = 0;
  Timer? _recordTimer;

  Future<void> _startRecord() async {
    final s = Store.I;
    if (!s.consentEffective('录音播报')) {
      // 先刷新服务端同意状态再判一次, 免得对方刚同意本机还没同步就误报
      await s.syncConsentServer();
      if (!mounted) return;
      if (!s.consentEffective('录音播报')) {
        toast(context, '录音播报未生效：${s.consentLabel('录音播报')}');
        return;
      }
    }
    final st = await Permission.microphone.request();
    if (!st.isGranted) {
      if (mounted) toast(context, '需要麦克风权限才能录音');
      return;
    }
    final ok = await DeviceBridge.startRecord();
    if (!ok) {
      if (mounted) toast(context, '录音启动失败');
      return;
    }
    setState(() {
      _recording = true;
      _recordSecs = 0;
    });
    if (!_pressing) {
      // 权限弹窗期间已松手: 直接结束发送, 不录个不停
      await _stopAndSend();
      return;
    }
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _recordSecs++);
      if (_recordSecs >= 60) _stopAndSend();
    });
  }

  Future<void> _stopAndSend() async {
    if (!_recording) return;
    _recordTimer?.cancel();
    setState(() => _recording = false);
    final r = await DeviceBridge.stopRecord();
    final data = r?['data'] as String? ?? '';
    final durMs = (r?['durMs'] as num?)?.toInt() ?? 0;
    if (data.isEmpty || durMs < 800) {
      if (mounted) toast(context, '录音太短，已取消');
      return;
    }
    await Store.I.sendCommand('voice', data: data, durMs: durMs);
    if (mounted) {
      toast(context, '录音已发送，${Store.I.displayTa} 手机会自动播放');
    }
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    if (_recording) DeviceBridge.cancelRecord();
    super.dispose();
  }

  Widget _cmd(String title, String desc, String consentKey,
      VoidCallback onTap) {
    final s = Store.I;
    final ok = s.consentEffective(consentKey);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: clayCard(
        onTap: ok
            ? onTap
            : () async {
                await s.syncConsentServer();
                if (context.mounted) {
                  toast(context,
                      s.consentEffective(consentKey)
                          ? '同意状态已刷新，再点一次'
                          : '$consentKey未生效：${s.consentLabel(consentKey)}');
                }
              },
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                Text(desc,
                    style: TextStyle(color: subInk, fontSize: 12, height: 1.4)),
              ],
            ),
          ),
          CuteTag(Text(ok ? '已同意' : '待同意')),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '远程守护',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          final dev = s.partnerDeviceState;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: pinkSoft,
                child: Text(
                  dev.isEmpty
                      ? '${s.displayTa} 手机状态等待同步（双方同意「手机状态」后显示）'
                      : '${s.displayTa}：${dev['screenOn'] == true ? '屏幕亮着' : '休眠中'}'
                          '${dev['locked'] == true ? ' · 已锁屏' : ''}'
                          ' · 电量 ${s.partnerBattery ?? '--'}%'
                          ' · ${s.partnerNetworkLabel}',
                  style: TextStyle(height: 1.5, color: ink),
                ),
              ),
              const SizedBox(height: 12),
              clayCard(
                child: Text(
                  '授权状态：双方同意 ${s.consentEffective('远程锁屏') ? '锁屏✓' : '锁屏待同意'} · '
                  '${s.consentEffective('实时截屏') ? '截屏✓' : '截屏待同意'} · '
                  '${s.consentEffective('录音播报') ? '录音✓' : '录音待同意'}\n'
                  '${s.displayTa} 设备管理员：${dev.isEmpty ? '等待同步（双方同意手机状态后显示）' : dev['deviceAdmin'] == true ? '已授权' : '未授权（锁机用不了，让 Ta 在双人绑定页开远程锁屏并授权）'} · '
                  '后台定位：${s.partnerLocationAlways ? '始终允许✓' : '未始终允许（到达/离开提醒可能不触发）'}'
                  '${s.lastCommandStatus.isEmpty ? '' : '\n${s.lastCommandStatus}'}',
                  style: TextStyle(height: 1.6, color: ink, fontSize: 12),
                ),
              ),
              const SizedBox(height: 14),
              _cmd('一键锁机', '锁定 ${s.displayTa} 的手机屏幕（需对方授权设备管理员）',
                  '远程锁屏', () async {
                await s.sendCommand('lock');
                if (context.mounted) toast(context, '锁机指令已发送');
              }),
              _cmd('对方确认后截屏', '发起后 ${s.displayTa} 手机会弹录屏确认，Ta 点允许才截屏（安卓系统限制，不能静默截）',
                  '实时截屏', () async {
                await s.sendCommand('screenshot');
                if (context.mounted) toast(context, '截屏指令已发送');
              }),
              if (s.partnerScreenB64.isNotEmpty) ...[
                clayCard(
                  child: Column(children: [
                    Text('${s.displayTa} 确认后截的屏',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, color: ink)),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.memory(base64Decode(s.partnerScreenB64)),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
              ],
              clayCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('录音播报',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: ink)),
                    const SizedBox(height: 6),
                    Text(
                      s.consentEffective('录音播报')
                          ? '按住下面按钮录音，松开就发送，Ta 手机会自动播放你的原声，不用 Ta 点播放，播放完你会收到提示。最长 60 秒。双方同意开关已开，任意一方关掉立即失效。'
                          : '按住录音，松开发送，Ta 手机自动播放你的原声。双方先在双人绑定页同意「录音播报」才能发送，任意一方关掉立即失效。',
                      style: TextStyle(color: subInk, fontSize: 12, height: 1.5),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTapDown: (_) { _pressing = true; _startRecord(); },
                      onTapUp: (_) { _pressing = false; _stopAndSend(); },
                      onTapCancel: () {
                        _pressing = false;
                        if (_recording) {
                          _recordTimer?.cancel();
                          setState(() => _recording = false);
                          DeviceBridge.cancelRecord();
                          toast(context, '录音已取消');
                        }
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        decoration: BoxDecoration(
                          color: _recording ? pink : pinkSoft,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: ink, width: 2),
                        ),
                        child: Text(
                          _recording
                              ? '正在录音 $_recordSecs 秒 · 松开发送'
                              : '按住录音 · 松开发送',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: _recording ? Colors.white : ink),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              clayCard(
                color: yellowSoft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('紧急求助',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: ink)),
                    const SizedBox(height: 6),
                    Text('如果你遇到了危险，建议立即联系对方或报警。',
                        style: TextStyle(color: subInk, height: 1.5)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: CuteButton(
                          secondary: true,
                          onPressed: () =>
                              launchUrl(Uri.parse('tel:110')),
                          child: const Text('110 报警'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CuteButton(
                          onPressed: () => callPartner(context),
                          child: const Text('拨打 Ta 的电话'),
                        ),
                      ),
                    ]),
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

// 授权中心已合并进「隐私与权限」页(2026-12-21): 旧入口统一跳合并页,
// 系统授权内容在下方 SystemAuthSection, 隐私页内嵌展示, 不再有独立页。
class AuthPage extends StatelessWidget {
  const AuthPage({super.key});
  @override
  Widget build(BuildContext context) => const PrivacyPage();
}

class SystemAuthSection extends StatefulWidget {
  const SystemAuthSection({super.key});
  @override
  State<SystemAuthSection> createState() => _SystemAuthSectionState();
}

class _SystemAuthSectionState extends State<SystemAuthSection> {
  String _loc = '未检查';
  String _locAlways = '未检查';
  String _noti = '未检查';
  String _batt = '未检查';

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final loc = await Permission.locationWhenInUse.status;
      final locAlways = await Permission.locationAlways.status;
      final noti = await Permission.notification.status;
      final batt = await Permission.ignoreBatteryOptimizations.status;
      if (!mounted) return;
      setState(() {
        _loc = loc.isGranted ? '已开启' : '未开启';
        _locAlways = locAlways.isGranted ? '始终允许' : '未始终允许';
        _noti = noti.isGranted ? '已开启' : '未开启';
        _batt = batt.isGranted ? '已关闭优化' : '未关闭';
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
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 3),
                    Text(desc,
                        style: TextStyle(color: subInk, fontSize: 12, height: 1.4)),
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
    // 内嵌在隐私与权限页的 ListView 里, 自己只出 Column 不嵌套滚动。
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('系统授权',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
          const SizedBox(height: 4),
          Text(
            '系统授权在各自手机上开启；双人共享还要双方都同意才生效，开关在上方管理。',
            style: TextStyle(color: subInk, height: 1.5, fontSize: 12),
          ),
          const SizedBox(height: 12),
          _row('定位共享', '开启后双方位置、距离与轨迹点实时同步。', _loc,
              () async {
            final st = await Permission.locationWhenInUse.request();
            await _check();
            if (st.isGranted) await s.refreshMyStatus();
          }),
          _row('后台定位（始终允许）',
              '到达/离开提醒要锁屏时也能定位，定位权限必须选「始终允许」。点这里申请，没弹框就去系统设置→应用→Aimely→权限→位置改。',
              _locAlways, () async {
            final ok = await s.requestBackgroundLocation();
            await _check();
            if (!ok && mounted) {
              toast(context, '请在系统设置里把 Aimely 位置权限改成「始终允许」');
              await openAppSettings();
            }
          }),
          _row(
              'WiFi 名称',
              '安卓规定读 WiFi 名要定位权限。当前本机 WiFi：${s.myWifi.isEmpty ? '未读到（开定位后刷新）' : s.myWifi}；对方网络：${s.partnerNetworkLabel}',
              s.myWifi.isEmpty ? '待读取' : '已读取', () async {
            await Permission.locationWhenInUse.request();
            await s.refreshMyStatus();
            await _check();
            if (mounted) setState(() {});
          }),
          _row('步数', '读取本机计步传感器，同意自动报备后同步给对方。当前 ${s.mySteps ?? '--'} 步。',
              s.mySteps != null ? '已读取' : '待授权', () async {
            await s.requestStepsPermission();
            await _check();
            if (mounted) setState(() {});
          }),
          _row('通知', '报备、权限请求、紧急联系靠通知提醒。', _noti, () async {
            await Permission.notification.request();
            await _check();
          }),
          const SizedBox(height: 6),
          Text('后台保活（消息实时送达）',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
          const SizedBox(height: 4),
          Text('不开保活，关掉 App 后系统可能杀后台，Ta 的消息要等你打开 App 才收到。按下面三步设置一次就好。',
              style: TextStyle(color: subInk, height: 1.5, fontSize: 12)),
          const SizedBox(height: 12),
          _row('① 关闭电池优化', '允许 Aimely 后台运行，不被系统省电杀掉。点这里会弹系统确认，选「允许」。', _batt, () async {
            final st = await Permission.ignoreBatteryOptimizations.request();
            await _check();
            if (!st.isGranted && mounted) {
              toast(context, '没开成的话：设置→应用→Aimely→电池→选「无限制/不优化」');
            }
          }),
          _row('② 锁定后台', '在最近任务里把 Aimely 锁住，清理后台时不会被清掉。点这里看各品牌步骤。', '看步骤', () {
            showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('锁定后台步骤'),
                content: const SingleChildScrollView(
                  child: Text(
                      '先做通用一步：打开最近任务（多任务）界面，找到 Aimely 卡片按下面对应品牌锁定，清理后台时就不会被清掉。\n\n'
                      '【小米 / 红米 HyperOS、MIUI】\n'
                      '最近任务长按 Aimely 卡片→点「锁定」；再到 设置→应用设置→应用管理→Aimely→省电策略选「无限制」，并打开「自启动」。\n\n'
                      '【华为 / 荣耀 HarmonyOS、MagicOS】\n'
                      '最近任务里下拉 Aimely 卡片，出现小锁即锁定；再到 设置→应用→应用启动管理→Aimely，关「自动管理」，手动打开「允许自启动 / 关联启动 / 后台活动」。\n\n'
                      '【OPPO / 一加 ColorOS】\n'
                      '最近任务长按 Aimely 卡片→「锁定」；再到 设置→应用→Aimely→耗电管理，选「允许后台运行」并打开「自启动」。\n\n'
                      '【vivo / iQOO OriginOS】\n'
                      '最近任务长按 Aimely 卡片→「锁定」；再到 设置→应用与权限→权限管理→自启动打开 Aimely，电池里选「允许后台高耗电」。\n\n'
                      '【三星 One UI】\n'
                      '最近任务点 Aimely 图标→「锁定此应用程序」；再到 设置→应用程序→Aimely→电池选「不受限制」，并在 设置→电池→后台使用限制里把 Aimely 加入「从不自动休眠」。\n\n'
                      '【魅族 Flyme】\n'
                      '最近任务长按 Aimely 卡片→「锁定」；设置→应用管理→Aimely→权限管理打开「后台运行」和「自启动」。\n\n'
                      '【realme】\n'
                      '最近任务长按 Aimely 卡片→「锁定」；设置→应用→Aimely→耗电管理选「允许后台运行」。\n\n'
                      '找不到对应选项也没关系：把上面①关闭电池优化和③后台守护都打开，效果一样。'),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('知道了')),
                ],
              ),
            );
          }),
          _row('③ 后台守护（前台服务）',
              '开启后通知栏有一条低调常驻通知，系统不会杀 Aimely，Ta 的消息和报备关掉 App 也能实时弹通知提醒。',
              s.keepAliveOn ? '已开启' : '未开启', () async {
            if (s.keepAliveOn) {
              s.keepAliveOn = false;
              await AimelyKeepAlive.stop();
              await s.save();
              if (mounted) toast(context, '后台守护已关闭');
            } else {
              await Permission.notification.request();
              final ok = await AimelyKeepAlive.start();
              s.keepAliveOn = ok;
              await s.save();
              if (mounted) {
                toast(context, ok ? '后台守护已开启，通知栏能看到常驻通知' : '开启失败，请先允许通知权限再试');
              }
            }
            await _check();
            if (mounted) setState(() {});
          }),
        ],
    );
  }
}

// ---------- 我的 ----------


// ---------- 账号封禁页 + 申诉入口 ----------
class BannedPage extends StatefulWidget {
  const BannedPage({super.key});
  @override
  State<BannedPage> createState() => _BannedPageState();
}

class _BannedPageState extends State<BannedPage> {
  final _contentCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _contentCtrl.dispose();
    _contactCtrl.dispose();
    super.dispose();
  }

  String get _appealLabel {
    final s = Store.I;
    switch (s.appealStatus) {
      case 'pending':
        return '申诉审核中，管理员处理后结果会显示在这里';
      case 'rejected':
        return s.appealReviewNote.isEmpty
            ? '上次申诉未通过，可以补充说明后重新提交'
            : '上次申诉未通过：${s.appealReviewNote}。可以补充说明后重新提交';
      case 'approved':
        return '申诉已通过，点「刷新状态」即可恢复使用';
      default:
        return '如认为封禁有误，在下方写清情况提交申诉';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Store.I.appBg,
      body: CuteBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Store.I,
            builder: (context, _) {
              final s = Store.I;
              final pending = s.appealStatus == 'pending';
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const SizedBox(height: 36),
                  const Center(child: StickerIcon('shield', size: 84)),
                  const SizedBox(height: 16),
                  Text('账号已被封禁',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w900,
                          color: ink)),
                  const SizedBox(height: 10),
                  Text(
                    '账号 ${s.accountEmail} 已被管理员封禁，暂时不能使用 Aimely。'
                    '\n封禁时情侣绑定已自动解除，解封后不会自动恢复，需重新配对。'
                    '${s.banReason.isEmpty ? '' : '\n封禁原因：${s.banReason}'}'
                    '${s.bannedAt.isEmpty ? '' : '\n封禁时间：${s.bannedAt.replaceAll('T', ' ').split('.').first}'}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: subInk, height: 1.6),
                  ),
                  const SizedBox(height: 24),
                  clayCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('提交申诉',
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: ink)),
                        const SizedBox(height: 6),
                        Text(_appealLabel,
                            style: TextStyle(
                                color: subInk, height: 1.5, fontSize: 13)),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _contentCtrl,
                          enabled: !pending && !_busy,
                          maxLines: 4,
                          maxLength: 500,
                          decoration: cuteInput('写清申诉情况（5-500字）'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _contactCtrl,
                          enabled: !pending && !_busy,
                          maxLength: 100,
                          decoration: cuteInput('联系方式（可选，QQ/微信/邮箱）'),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: CuteButton(
                            icon: 'send',
                            onPressed: pending || _busy
                                ? null
                                : () async {
                                    setState(() => _busy = true);
                                    final msg = await s.submitBanAppeal(
                                        _contentCtrl.text, _contactCtrl.text);
                                    if (mounted) {
                                      setState(() => _busy = false);
                                      toast(context, msg);
                                    }
                                  },
                            child: Text(pending ? '申诉审核中' : '提交申诉'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: CuteButton(
                        secondary: true,
                        icon: 'update',
                        onPressed: _busy
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                await s.checkAccountStatus();
                                if (mounted) {
                                  setState(() => _busy = false);
                                  if (s.accountBanned) {
                                    toast(context, '账号仍在封禁中');
                                  }
                                }
                              },
                        child: const Text('刷新状态'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: CuteButton(
                        secondary: true,
                        icon: 'key',
                        onPressed: _busy
                            ? null
                            : () async {
                                await s.signOutAndClear();
                              },
                        child: const Text('退出登录'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  Text(
                    '也可以邮件申诉：写信到客服邮箱 2991792152@qq.com，'
                    '标题注明「账号申诉」，正文写清注册邮箱和申诉情况。'
                    '\n官方 QQ 群 1109731425',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: subInk, fontSize: 12, height: 1.5),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// ---------- 邮箱账号 (Supabase Auth, 验证码模式) ----------
class AccountPage extends StatefulWidget {
  const AccountPage({super.key, this.firstFlow = false, this.onSkip});
  final bool firstFlow; // 首次流程: 先登录/注册, 成功后去登记资料
  final VoidCallback? onSkip; // 首次流程暂不登录 (根页面不能 pop 时用)
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  // QQ 合成邮箱账号绑定真邮箱
  final _bindEmailCtrl = TextEditingController();
  final _bindCodeCtrl = TextEditingController();
  bool _bindCodeSent = false;
  int _bindCooldown = 0;
  Timer? _bindTimer;
  String _mode = 'login'; // login / register / reset
  final _meCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _sigCtrl = TextEditingController();
  String _birthday = '';
  final _myCallCtrl = TextEditingController();
  String _gender = 'secret';

  @override
  void initState() {
    super.initState();
    _meCtrl.text = Store.I.me;
    _cityCtrl.text = Store.I.myCity;
    _sigCtrl.text = Store.I.mySignature;
    _birthday = Store.I.myBirthday;
    _myCallCtrl.text = Store.I.myCall;
    _gender = Store.I.myGender;
  }
  bool _codeSent = false;
  bool _agreedLegal = false; // 协议同意不默认勾选, 酷安审核与合规要求
  bool _busy = false;
  bool _showPass = false;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _passCtrl.dispose();
    _bindEmailCtrl.dispose();
    _bindCodeCtrl.dispose();
    _bindTimer?.cancel();
    _meCtrl.dispose();
    _cityCtrl.dispose();
    _sigCtrl.dispose();
    _myCallCtrl.dispose();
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

  Future<bool?> _emailRegistered(String email) async {
    final sb = _sb;
    if (sb == null) return null;
    try {
      final r = await sb.rpc('email_registered', params: {'p_email': email});
      return r == true;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _ensureLegal() async {
    if (_agreedLegal) return true;
    final ok = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '协议提醒',
      barrierColor: ink.withValues(alpha: 0.38),
      transitionDuration: const Duration(milliseconds: 320),
      transitionBuilder: (_, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: 0.92, end: 1.0)
              .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
          child: child,
        ),
      ),
      pageBuilder: (ctx, _, _) => AlertDialog(
        title: Row(children: [
          const StickerIcon('heart', size: 34, bare: true),
          const SizedBox(width: 8),
          Text('先同意一下', style: TextStyle(color: ink, fontWeight: FontWeight.w900)),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('继续前请阅读并同意《用户协议》和《隐私政策》。敏感共享功能会在开启时再单独征求双方同意。',
              style: TextStyle(color: subInk, height: 1.6)),
          const SizedBox(height: 8),
          Wrap(spacing: 4, children: [
            TextButton(onPressed: () => push(ctx, const LegalPage(title: '用户协议', body: aimelyUserAgreement)), child: const Text('查看用户协议')),
            TextButton(onPressed: () => push(ctx, const LegalPage(title: '隐私政策', body: aimelyPrivacyPolicy)), child: const Text('查看隐私政策')),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('暂不')),
          CuteButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('同意并继续')),
        ],
      ),
    );
    if (ok == true && mounted) setState(() => _agreedLegal = true);
    return ok == true;
  }

  Future<void> _sendCode() async {
    if (!await _ensureLegal() || !mounted) return;
    final sb = _sb;
    if (sb == null) { toast(context, '账号服务没连上，检查网络'); return; }
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) { toast(context, '先填对邮箱'); return; }
    setState(() => _busy = true);
    try {
      final registered = await _emailRegistered(email);
      if (!mounted) return;
      if (_mode == 'register' && registered == true) {
        toast(context, '这个邮箱已注册，直接登录');
        setState(() => _mode = 'login');
        return;
      }
      if (_mode == 'reset' && registered == false) {
        toast(context, '这个邮箱还没注册，先注册');
        setState(() => _mode = 'register');
        return;
      }
      await sb.auth.signInWithOtp(email: email,
          shouldCreateUser: _mode == 'register');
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

  Future<void> _verifyAndSetPassword() async {
    if (!await _ensureLegal() || !mounted) return;
    final sb = _sb;
    if (sb == null) { toast(context, '账号服务没连上，检查网络'); return; }
    final email = _emailCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    final pass = _passCtrl.text;
    if (!email.contains('@')) { toast(context, '先填对邮箱'); return; }
    if (code.length != 6) { toast(context, '填邮箱里的 6 位验证码'); return; }
    if (pass.length < 8 || !RegExp(r'[A-Za-z]').hasMatch(pass) || !RegExp(r'[0-9]').hasMatch(pass)) {
      toast(context, '密码要字母+数字，最少 8 位'); return;
    }
    setState(() => _busy = true);
    try {
      await sb.auth.verifyOTP(email: email, token: code, type: OtpType.email);
      await sb.auth.updateUser(UserAttributes(password: pass));
      if (!mounted) return;
      toast(context, _mode == 'register' ? '注册成功，欢迎来到 Aimely' : '密码已重置并登录');
      if (widget.firstFlow && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    if (!await _ensureLegal() || !mounted) return;
    final sb = _sb;
    if (sb == null) { toast(context, '账号服务没连上，检查网络'); return; }
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) { toast(context, '先填对邮箱'); return; }
    if (_passCtrl.text.isEmpty) { toast(context, '填密码'); return; }
    setState(() => _busy = true);
    try {
      await sb.auth.signInWithPassword(email: email, password: _passCtrl.text);
      if (!mounted) return;
      toast(context, '登录成功');
      if (widget.firstFlow && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        final m = e.toString();
        toast(context, m.contains('Invalid login')
            ? '邮箱或密码不对；没设过密码点忘记密码'
            : _err(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // QQ 一键登录 / 绑定: 先同意协议 -> 拉起 QQ 授权 -> 服务端验真伪。
  // login: 服务端回一次性令牌换 session; bind: 绑到当前登录账号。
  Future<void> _qqAuth({required bool bind}) async {
    if (!await _ensureLegal() || !mounted) return;
    final sb = _sb;
    if (sb == null) { toast(context, '账号服务没连上，检查网络'); return; }
    if (!await qqInstalled()) {
      if (mounted) toast(context, '没检测到 QQ，请先安装并登录 QQ，或用邮箱登录');
      return;
    }
    setState(() => _busy = true);
    try {
      final auth = await qqAuthorize();
      if (!mounted) return;
      if (!auth.ok) { toast(context, auth.error); return; }
      final res = await sb.functions.invoke('qq-login', body: {
        'openid': auth.openid,
        'accessToken': auth.accessToken,
        'mode': bind ? 'bind' : 'login',
      });
      if (!mounted) return;
      final data = res.data;
      if (data is! Map || data['ok'] != true) {
        final msg = data is Map ? '${data['message'] ?? ''}' : '';
        toast(context, msg.isEmpty ? 'QQ 登录失败，稍后再试' : msg);
        return;
      }
      if (bind) {
        Store.I.markQqBound();
        toast(context, '${data['message'] ?? 'QQ 绑定成功'}');
        return;
      }
      final tokenHash = '${data['tokenHash'] ?? ''}';
      if (tokenHash.isEmpty) { toast(context, 'QQ 登录失败，稍后再试'); return; }
      await sb.auth.verifyOTP(tokenHash: tokenHash, type: OtpType.magiclink);
      if (!mounted) return;
      toast(context, '${data['message'] ?? 'QQ 登录成功'}');
      if (widget.firstFlow && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on FunctionException catch (e) {
      if (mounted) {
        final d = e.details;
        final msg = d is Map ? '${d['message'] ?? ''}' : '';
        toast(context, msg.isEmpty ? 'QQ 登录失败，稍后再试' : msg);
      }
    } catch (_) {
      if (mounted) toast(context, 'QQ 登录失败，检查网络再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // QQ 合成邮箱账号绑定真邮箱: 服务端 bind-email 发验证码到目标邮箱,
  // 验证通过后服务端直接改账号邮箱 (原生换邮箱要确认旧合成邮箱, 走不通)。
  void _startBindCooldown() {
    _bindCooldown = 60;
    _bindTimer?.cancel();
    _bindTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() => _bindCooldown--);
      if (_bindCooldown <= 0) t.cancel();
    });
  }

  Future<Map?> _invokeBindEmail(Map<String, dynamic> body) async {
    final sb = _sb;
    if (sb == null) { toast(context, '账号服务没连上，检查网络'); return null; }
    try {
      final res = await sb.functions.invoke('bind-email', body: body);
      final data = res.data;
      return data is Map ? data : null;
    } on FunctionException catch (e) {
      final d = e.details;
      return d is Map ? d : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendBindCode() async {
    final email = _bindEmailCtrl.text.trim();
    if (!email.contains('@') || email.toLowerCase().endsWith('@qq.aimely.local')) {
      toast(context, '先填对邮箱');
      return;
    }
    setState(() => _busy = true);
    try {
      final data = await _invokeBindEmail({'mode': 'send', 'email': email});
      if (!mounted) return;
      if (data == null) { toast(context, '发送失败，检查网络再试'); return; }
      if (data['ok'] == true) {
        setState(() => _bindCodeSent = true);
        _startBindCooldown();
      }
      toast(context, '${data['message'] ?? '发送失败，稍后再试'}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyBindEmail() async {
    final code = _bindCodeCtrl.text.trim();
    if (code.length != 6) { toast(context, '填邮箱里的 6 位验证码'); return; }
    setState(() => _busy = true);
    try {
      final data = await _invokeBindEmail({'mode': 'verify', 'code': code});
      if (!mounted) return;
      if (data == null) { toast(context, '绑定失败，检查网络再试'); return; }
      if (data['ok'] == true) {
        await Store.I.onEmailBound('${data['email'] ?? ''}');
        if (!mounted) return;
        setState(() {
          _bindCodeSent = false;
          _bindCodeCtrl.clear();
        });
      }
      toast(context, data['ok'] == true
          ? '邮箱绑定成功：${data['email'] ?? ''}，通知以后发到这里'
          : '${data['message'] ?? '绑定失败，稍后再试'}');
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
          final firstLogin = widget.firstFlow && !s.loggedIn;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (firstLogin) ...[
                const SizedBox(height: 24),
                Center(child: Image.asset('assets/icon.png', width: 84, height: 84)),
                const SizedBox(height: 14),
                Text('欢迎来到 Aimely',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 27, fontWeight: FontWeight.w900, color: ink)),
                const SizedBox(height: 8),
                Text('先登录或注册账号，\n登录后再登记你的名字和身份。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: subInk, height: 1.6)),
                const SizedBox(height: 24),
              ],
              if (!firstLogin) ...[
              clayCard(
                child: Row(children: [
                  GestureDetector(
                    onTap: () => pickAndSetAvatar(context),
                    child: CuteAvatar(
                        name: s.me.isEmpty ? '我' : s.me,
                        blue: true,
                        imageBytes: s.myAvatarBytes),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.displayMe,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: ink)),
                        Text('点头像更换，下方只改你自己的资料',
                            style: TextStyle(color: subInk, fontSize: 12)),
                      ],
                    ),
                  ),
                  CuteButton(
                    secondary: true,
                    onPressed: () => pickAndSetAvatar(context),
                    child: const Text('换头像'),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              clayCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('我的资料',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: ink)),
                    const SizedBox(height: 12),
                    TextField(
                        controller: _meCtrl,
                        maxLength: 12,
                        decoration: cuteInput('我的昵称')),
                    const SizedBox(height: 6),
                    Text('我的身份',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 8),
                    GenderPicker(
                        value: _gender,
                        onChanged: (v) => setState(() => _gender = v)),
                    const SizedBox(height: 12),
                    TextField(controller: _myCallCtrl, maxLength: 12,
                        decoration: cuteInput('希望 Ta 称呼我')),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: CuteButton(secondary: true,
                        onPressed: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(context: context,
                            initialDate: DateTime.tryParse(_birthday) ?? DateTime(now.year - 20),
                            firstDate: DateTime(1950), lastDate: now);
                          if (picked != null) setState(() => _birthday = Store.dayKey(picked));
                        },
                        child: Text(_birthday.isEmpty ? '选我的生日' : '生日 $_birthday'))),
                      const SizedBox(width: 10),
                      Expanded(child: Text(
                        () { final b = DateTime.tryParse(_birthday); if (b == null) return '年龄：选生日后自动算';
                          final now = DateTime.now(); var a = now.year - b.year;
                          if (now.month < b.month || (now.month == b.month && now.day < b.day)) a--;
                          return '年龄：$a 岁'; }(),
                        style: TextStyle(color: subInk, fontWeight: FontWeight.w800))),
                    ]),
                    const SizedBox(height: 10),
                    TextField(controller: _cityCtrl, maxLength: 20,
                        decoration: cuteInput('我所在的城市')),
                    const SizedBox(height: 10),
                    TextField(controller: _sigCtrl, maxLength: 40,
                        decoration: cuteInput('我的个性签名')),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: CuteButton(
                        onPressed: () {
                          if (_meCtrl.text.trim().isEmpty) {
                            toast(context, '先填你的昵称');
                            return;
                          }
                          s.update(() {
                            s.me = _meCtrl.text.trim();
                            s.myGender = _gender;
                            s.myBirthday = _birthday;
                            s.myCity = _cityCtrl.text.trim();
                            s.mySignature = _sigCtrl.text.trim();
                            s.myCall = _myCallCtrl.text.trim();
                          });
                          if (s.bound) {
                            s.publishProfile();
                            SyncService.I.publishStatus();
                          }
                          toast(context, '已保存');
                        },
                        icon: 'save',
                        child: const Text('保存资料'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ],
              if (s.loggedIn) ...[
                clayCard(
                  color: greenSoft,
                  child: Column(
                    children: [
                      const StickerIcon('key', size: 72),
                      const SizedBox(height: 8),
                      Text(s.accountEmail.endsWith('@qq.aimely.local')
                              ? 'QQ 登录账号'
                              : s.accountEmail,
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      const SizedBox(height: 4),
                      Text(
                          '情侣码 ${s.coupleCode.isEmpty ? '未绑定' : s.coupleCode} · 我是${s.myGenderLabel}${s.myAge != null ? ' · ${s.myAge}岁' : ''}${s.myCity.isNotEmpty ? ' · ${s.myCity}' : ''}',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: subInk)),
                      const SizedBox(height: 6),
                      Text('这些资料已跟账号绑定，换手机登录自动恢复',
                          style: TextStyle(color: subInk, fontSize: 12)),
                      const SizedBox(height: 14),
                      if (widget.firstFlow) ...[
                        SizedBox(
                          width: double.infinity,
                          child: CuteButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: 'home',
                            child: const Text('进入我们的空间'),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (s.qqBound == true)
                        const CuteButton(
                          secondary: true,
                          onPressed: null,
                          icon: 'check',
                          child: Text('QQ 已绑定'),
                        )
                      else
                        CuteButton(
                          secondary: true,
                          onPressed: _busy ? null : () => _qqAuth(bind: true),
                          icon: 'chat',
                          child: const Text('绑定 QQ（以后一键登录）'),
                        ),
                      const SizedBox(height: 10),
                      CuteButton(
                        secondary: true,
                        onPressed: () async {
                          await s.signOutAndClear();
                          if (context.mounted) toast(context, '已退出登录，本机资料已清空');
                        },
                        child: const Text('退出登录'),
                      ),
                    ],
                  ),
                ),
                if (s.isQqSyntheticEmail) ...[
                  const SizedBox(height: 14),
                  clayCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          const StickerIcon('mail', size: 40, bare: true),
                          const SizedBox(width: 8),
                          Text('绑定邮箱',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: ink)),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                            '你是用 QQ 登录的，账号还没有真邮箱，欢迎邮件、会员到账和内测发放都发不到你手里。绑一个常用邮箱就能收了，QQ 一键登录照常能用，会员和打卡不丢。',
                            style: TextStyle(
                                color: subInk, fontSize: 12, height: 1.5)),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _bindEmailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: cuteInput('你的常用邮箱'),
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(
                            child: TextField(
                              controller: _bindCodeCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              decoration: cuteInput('6 位验证码'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CuteButton(
                            secondary: true,
                            onPressed: (_busy || _bindCooldown > 0)
                                ? null
                                : _sendBindCode,
                            child: Text(_bindCooldown > 0
                                ? '${_bindCooldown}s 后重发'
                                : (_bindCodeSent ? '重新发送' : '发送验证码')),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: CuteButton(
                            onPressed: _busy ? null : _verifyBindEmail,
                            icon: 'check',
                            child: Text(_busy ? '处理中…' : '验证并绑定'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ] else ...[
                clayCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        for (final m in const [('login', '登录'), ('register', '注册')])
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: CuteButton(
                              secondary: _mode != m.$1,
                              onPressed: () => setState(() {
                                _mode = m.$1;
                                _codeSent = false;
                              }),
                              child: Text(m.$2),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 10),
                      Text(
                          _mode == 'login'
                              ? '邮箱 + 密码登录，情侣码、身份与称呼跟账号绑定，换手机不丢。'
                              : _mode == 'register'
                                  ? '邮箱收验证码，验证后设置密码完成注册。'
                                  : '邮箱收验证码，验证后设置新密码。',
                          style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: cuteInput('邮箱'),
                      ),
                      if (_mode != 'login') ...[
                        const SizedBox(height: 10),
                        Row(children: [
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
                            onPressed: (_busy || _cooldown > 0) ? null : _sendCode,
                            child: Text(_cooldown > 0
                                ? '${_cooldown}s 后重发'
                                : (_codeSent ? '重新发送' : '发送验证码')),
                          ),
                        ]),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: _passCtrl,
                        obscureText: !_showPass,
                        decoration: cuteInput(
                          _mode == 'login' ? '密码' : '设置密码（字母+数字，最少 8 位）',
                          suffixIcon: IconButton(
                            icon: Icon(_showPass ? Icons.visibility : Icons.visibility_off,
                                color: subInk, size: 22),
                            onPressed: () => setState(() => _showPass = !_showPass),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Semantics(
                            label: '同意用户协议和隐私政策',
                            checked: _agreedLegal,
                            child: AnimatedScale(
                              scale: _agreedLegal ? 1.12 : 1,
                              duration: const Duration(milliseconds: 260),
                              curve: Curves.easeOutBack,
                              child: Checkbox(
                                value: _agreedLegal,
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                onChanged: (v) {
                                  HapticFeedback.selectionClick();
                                  setState(() => _agreedLegal = v ?? false);
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          // 同意条款必须一行: 不用 Wrap/TextButton(默认内边距会把
                          // 《隐私政策》挤到第二行), 窄屏整体等比缩小也不折行。
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('我已阅读并同意',
                                      maxLines: 1,
                                      style: TextStyle(fontSize: 13)),
                                  GestureDetector(
                                    onTap: () => push(context, const LegalPage(
                                        title: '用户协议',
                                        body: aimelyUserAgreement)),
                                    child: const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 8),
                                      child: Text('《用户协议》',
                                          maxLines: 1,
                                          style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFFC24B6B))),
                                    ),
                                  ),
                                  const Text('和',
                                      maxLines: 1,
                                      style: TextStyle(fontSize: 13)),
                                  GestureDetector(
                                    onTap: () => push(context, const LegalPage(
                                        title: '隐私政策',
                                        body: aimelyPrivacyPolicy)),
                                    child: const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 8),
                                      child: Text('《隐私政策》',
                                          maxLines: 1,
                                          style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFFC24B6B))),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: CuteButton(
                          onPressed: _busy
                              ? null
                              : (_mode == 'login' ? _login : _verifyAndSetPassword),
                          icon: 'key',
                          child: Text(_busy
                              ? '处理中…'
                              : _mode == 'login'
                                  ? '登录'
                                  : _mode == 'register'
                                      ? '验证并注册'
                                      : '验证并重置密码'),
                        ),
                      ),
                      if (_mode == 'login')
                        Center(
                          child: TextButton(
                            onPressed: () => setState(() {
                              _mode = 'reset';
                              _codeSent = false;
                            }),
                            child: Text('忘记密码',
                                style: TextStyle(color: subInk)),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(child: Divider(color: subInk.withValues(alpha: 0.35))),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text('或', style: TextStyle(color: subInk, fontSize: 12)),
                        ),
                        Expanded(child: Divider(color: subInk.withValues(alpha: 0.35))),
                      ]),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: CuteButton(
                          secondary: true,
                          onPressed: _busy ? null : () => _qqAuth(bind: false),
                          icon: 'chat',
                          child: const Text('QQ 一键登录'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('新用户 QQ 首登自动建号；老用户先邮箱登录，再在账号页绑定 QQ，会员和打卡不丢。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
                      if (widget.firstFlow) ...[
                        const SizedBox(height: 10),
                        Center(
                          child: TextButton(
                            onPressed: widget.onSkip ??
                                () => Navigator.of(context).pop(),
                            child: Text('暂不登录，先逛逛',
                                style: TextStyle(color: subInk)),
                          ),
                        ),
                      ],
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
                        GestureDetector(
                          onTap: () => pickAndSetAvatar(context),
                          child: CuteAvatar(
                              name: s.me.isEmpty ? '我' : s.me,
                              blue: true,
                              imageBytes: s.myAvatarBytes),
                        ),
                        const SizedBox(width: 6),
                        const StickerIcon('heart', size: 26, bare: true),
                        const SizedBox(width: 6),
                        CuteAvatar(
                            name: s.bound && s.ta.isNotEmpty ? s.ta : '?',
                            imageBytes: s.partnerAvatarBytes, online: s.bound && s.partnerOnline),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.bound
                                    ? '${s.displayMe} 和 ${s.displayTa}'
                                    : s.displayMe,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                              Text(
                                s.bound
                                    ? '${s.showDays ? '在一起 ${s.days} 天 · ' : ''}情侣码 ${s.coupleCode}'
                                        ''
                                    : '未绑定 · 去双人绑定另一半',
                                style: TextStyle(color: subInk, fontSize: 12, height: 1.5),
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
                        leading: const StickerIcon('trophy', size: 52),
                        title: const Text('情侣成就'),
                        subtitle: Text('已解锁 ${s.unlockedAchievementCount} / ${coupleTitleCatalog.length} · 打卡、互动、抽奖、会员都能解锁'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const AchievementsPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('key', size: 52),
                        title: const Text('账号与登录'),
                        subtitle: Text(s.loggedIn
                            ? (s.isQqSyntheticEmail
                                ? 'QQ 登录账号 · 点进来绑定邮箱收通知'
                                : s.accountEmail)
                            : '邮箱注册登录，情侣码跟账号走'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const AccountPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('linkPair', size: 52),
                        title: const Text('双人绑定'),
                        subtitle: const Text('随机配对码、绑定状态'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const BindPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('photo', size: 52),
                        title: const Text('专属贴纸相框与主题'),
                        subtitle: Text('当前主题 ${s.themeName} · 相框 ${s.albumFrame}'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const BenefitsPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('lock', size: 52),
                        title: const Text('隐私与权限'),
                        subtitle: const Text('共享开关、系统授权、隐私政策、删除与注销'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const PrivacyPage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('update', size: 52),
                        title: const Text('检查更新'),
                        subtitle: const Text('当前版本 v$appVersion · 未上架，安装提示风险点继续安装'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => checkUpdate(context, manual: true),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('chat', size: 52),
                        title: const Text('联系客服'),
                        subtitle: Text(aimelyCsReady
                            ? 'Aimely 客服小me陪你聊，需要真人点微信客服'
                            : '客服即将开通 · 先进官方 QQ 群'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const CustomerServicePage()),
                      ),
                      CuteListTile(
                        leading: const StickerIcon('cube', size: 52),
                        title: const Text('关于与开源许可'),
                        subtitle: const Text('Aimely v$appVersion · 主要开源组件'),
                        trailing: const StickerIcon('chevron', size: 26, bare: true),
                        onTap: () => push(context, const AboutPage()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Aimely 由小方块信息技术工作室出品。',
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


// ---------- 头像选择与裁剪 ----------

/// 选图 -> 裁剪 -> 保存为我的头像并同步给对方
Future<void> pickAndSetAvatar(BuildContext context) async {
  try {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 88,
    );
    if (picked == null || !context.mounted) return;
    final bytes = await picked.readAsBytes();
    if (!context.mounted) return;
    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(builder: (_) => ListenableBuilder(
            listenable: Store.I,
            builder: (_, _) => AvatarCropPage(bytes: bytes))),
    );
    if (cropped == null || !context.mounted) return;
    Store.I.setMyAvatar(cropped);
    toast(context,
        Store.I.bound ? '头像已更换，对方那边也会同步' : '头像已更换，绑定后同步给对方');
  } catch (_) {
    if (context.mounted) toast(context, '选图失败，检查相册权限再试');
  }
}

class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({super.key, required this.bytes});
  final Uint8List bytes;
  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  final _boundaryKey = GlobalKey();
  bool _busy = false;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('no boundary');
      // 300 逻辑像素的裁剪框按 256/300 比例截取, 得到 256x256 头像
      final image = await boundary.toImage(pixelRatio: 256 / 300);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('encode failed');
      final png = byteData.buffer.asUint8List();
      final decoded = img.decodeImage(png);
      final jpeg = decoded == null
          ? png
          : Uint8List.fromList(img.encodeJpg(decoded, quality: 82));
      if (mounted) Navigator.of(context).pop(jpeg);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, '裁剪失败，换一张图试试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '裁剪头像',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('拖动和双指缩放，把脸放到圆圈里',
              textAlign: TextAlign.center,
              style: TextStyle(color: subInk)),
          const SizedBox(height: 16),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: SizedBox(
                width: 300,
                height: 300,
                child: Stack(
                  children: [
                    RepaintBoundary(
                      key: _boundaryKey,
                      child: SizedBox(
                        width: 300,
                        height: 300,
                        child: InteractiveViewer(
                          minScale: 0.5,
                          maxScale: 4,
                          child: Image.memory(widget.bytes,
                              width: 300, height: 300, fit: BoxFit.cover),
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 260,
                          height: 260,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: Colors.white, width: 3),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: CuteButton(
              onPressed: _busy ? null : _confirm,
              icon: 'check',
              child: Text(_busy ? '处理中…' : '用这张头像'),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- 情侣相册 ----------

class AlbumPage extends StatefulWidget {
  const AlbumPage({super.key});
  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  bool _busy = false;

  Future<void> _addPhoto() async {
    if (!Store.I.bound) {
      toast(context, '先绑定另一半，照片才能双人可见');
      push(context, const BindPage());
      return;
    }
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 88,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      // 控制器必须在 builder 外创建: 写在 builder 里每次重绘(键盘弹起/
      // 同步通知)都会新建空控制器, 用户打的字被清掉 (东东实测 0/40)
      final ctrl = TextEditingController();
      final caption = await showDialog<String>(
        context: context,
        builder: (dctx) {
          return AlertDialog(
            backgroundColor: Store.I.appBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
            title: Text('给照片写句话',
                style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              maxLength: 40,
              decoration: cuteInput('比如：第一次一起看海（可不填）'),
            ),
            actions: [
              CuteButton(
                secondary: true,
                onPressed: () => Navigator.of(dctx).pop(null),
                child: const Text('取消'),
              ),
              CuteButton(
                onPressed: () => Navigator.of(dctx).pop(ctrl.text),
                child: const Text('上传'),
              ),
            ],
          );
        },
      );
      ctrl.dispose();
      if (caption == null || !mounted) return;
      setState(() => _busy = true);
      final msg = await Store.I.addAlbumPhoto(bytes, caption);
      if (mounted) toast(context, msg);
    } catch (_) {
      if (mounted) toast(context, '上传失败，检查相册权限再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '情侣相册',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: pinkSoft,
                child: Row(
                  children: [
                    const StickerIcon('photo', size: 58),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              s.bound
                                  ? '我们的相册 · ${s.album.length} 张'
                                  : '绑定后双人可见',
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: ink)),
                          Text(
                              '原图存自己手机，缩略图同步给对方；对方点开看的是缩略图。',
                              style:
                                  TextStyle(color: subInk, fontSize: 12)),
                        ],
                      ),
                    ),
                    CuteButton(
                      onPressed: _busy ? null : _addPhoto,
                      icon: 'add',
                      child: Text(_busy ? '上传中…' : '上传照片'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (s.album.isEmpty)
                clayCard(
                  child: Column(
                    children: [
                      StickerIcon('photo', size: 84),
                      SizedBox(height: 12),
                      Text('相册还是空的',
                          style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      SizedBox(height: 8),
                      Text('绑定另一半后上传第一张合照，\n两个人都能在这里看到。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: subInk, height: 1.6)),
                    ],
                  ),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: s.album.length,
                  itemBuilder: (context, i) {
                    final photo = s.album[i];
                    final thumb = photo.thumbBytes;
                    return GestureDetector(
                      key: ValueKey(photo.id),
                      onTap: () =>
                          push(context, AlbumViewerPage(photo: photo)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (thumb != null)
                              Image.memory(thumb,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true)
                            else
                              Container(color: pinkSoft),
                            if (s.albumFrame != '无相框')
                              Positioned(
                                top: 4, right: 4,
                                child: StickerIcon(
                                    s.albumFrame == '星星贴纸' ? 'star' : (s.albumFrame == '彩虹相框' ? 'rainbow' : 'heart'),
                                    size: 34, bare: true),
                              ),
                            if (s.albumFrame == '彩虹相框')
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                          color: purple, width: 5),
                                    ),
                                  ),
                                ),
                              ),
                            if (photo.caption.isNotEmpty)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  color: Colors.black.withValues(alpha: 0.35),
                                  child: Text(photo.caption,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

class AlbumViewerPage extends StatefulWidget {
  const AlbumViewerPage({super.key, required this.photo});
  final AlbumPhoto photo;
  @override
  State<AlbumViewerPage> createState() => _AlbumViewerPageState();
}

class _AlbumViewerPageState extends State<AlbumViewerPage> {
  Uint8List? _full;

  @override
  void initState() {
    super.initState();
    readPhotoBytes(widget.photo.id).then((b) {
      if (mounted && b != null) setState(() => _full = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final date = DateTime.fromMillisecondsSinceEpoch(photo.ts);
    final bytes = _full ?? photo.thumbBytes;
    return SubPage(
      title: '照片',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: bytes != null
                ? Image.memory(bytes,
                    fit: BoxFit.contain, gaplessPlayback: true)
                : Container(height: 300, color: pinkSoft),
          ),
          const SizedBox(height: 14),
          if (photo.caption.isNotEmpty)
            Text(photo.caption,
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800, color: ink)),
          const SizedBox(height: 6),
          Text(
              '${photo.mine ? '我' : photo.owner} 上传 · ${date.year}-${date.month}-${date.day}'
              '${_full == null ? ' · 缩略图（原图在对方手机）' : ''}',
              style: TextStyle(color: subInk, fontSize: 12)),
          const SizedBox(height: 18),
          CuteButton(
            secondary: true,
            onPressed: () async {
              await Store.I.deleteAlbumPhoto(photo);
              if (context.mounted) {
                toast(context, '照片已删除，对方那边也会同步删除');
                Navigator.of(context).pop();
              }
            },
            child: const Text('删除这张照片'),
          ),
        ],
      ),
    );
  }
}

// ---------- 一起做的事情(100件小事) ----------

class TodoPage extends StatefulWidget {
  const TodoPage({super.key});
  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  int _filter = 0; // 0全部 1未完成 2已完成
  final _addCtrl = TextEditingController();

  @override
  void dispose() {
    _addCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '一起做的事情',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          final items = <(String, String)>[
            for (var i = 0; i < presetTodos.length; i++)
              if (!s.todoDeleted.contains('p$i'))
                ('p$i', presetTodos[i]),
            for (final c in s.todoCustom)
              if (!s.todoDeleted.contains(c.id)) (c.id, c.text),
          ].where((e) {
            final done = s.todoDone.contains(e.$1);
            return _filter == 0 || (_filter == 1 && !done) ||
                (_filter == 2 && done);
          }).toList();
          final total = s.todoTotal;
          final doneCount = s.todoDoneCount;
          // 懒加载: 以前100行塞进一个 CuteGroup 大 Column 全量构建绘制,
          // 滚动一帧一帧。现在 ListView.builder 只建可见行。
          final header = Column(children: [
              clayCard(
                color: yellowSoft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('100件小事 · 已完成 $doneCount/$total',
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: ink)),
                        ),
                        CuteTag(Text(total == 0
                            ? '0%'
                            : '${(doneCount * 100 / total).round()}%')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    CuteProgressBar(
                        value: total == 0 ? 0 : doneCount / total,
                        color: yellow),
                    const SizedBox(height: 8),
                    Text(
                        s.bound
                            ? '打卡和增删都会同步给对方，两个人一起完成。'
                            : '未绑定时先自己记，绑定后同步给对方。',
                        style:
                            TextStyle(color: subInk, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _addCtrl,
                      maxLength: 30,
                      decoration: cuteInput('自己加一件想一起做的事'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CuteButton(
                    onPressed: () {
                      if (_addCtrl.text.trim().isEmpty) {
                        toast(context, '先写一件想做的事');
                        return;
                      }
                      s.addTodoCustom(_addCtrl.text);
                      _addCtrl.clear();
                      toast(context, '已添加');
                    },
                    icon: 'add',
                    child: const Text('添加'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                children: [
                  for (final (i, label) in [(0, '全部'), (1, '未完成'), (2, '已完成')])
                    GestureDetector(
                      onTap: () => setState(() => _filter = i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 9),
                        decoration: BoxDecoration(
                          color: _filter == i ? pink : Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                              color: _filter == i ? pink : pinkSoft,
                              width: 2),
                        ),
                        child: Text(label,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: _filter == i ? Colors.white : ink)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ]);
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            cacheExtent: 160,
            itemCount: items.isEmpty ? 2 : items.length + 1,
            itemBuilder: (context, idx) {
              if (idx == 0) return header;
              if (items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text('这里空空的，换个筛选看看',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: subInk)),
                );
              }
              final e = items[idx - 1];
              final done = s.todoDone.contains(e.$1);
              return RepaintBoundary(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: CuteListTile(
                    leading:
                        StickerIcon(done ? 'check' : 'flag', size: 44),
                    title: Text(
                      e.$2,
                      style: TextStyle(
                        color: done ? subInk : ink,
                        decoration:
                            done ? TextDecoration.lineThrough : null,
                        decorationColor: pink.withValues(alpha: 0.85),
                        decorationStyle: TextDecorationStyle.wavy,
                        decorationThickness: 2.2,
                      ),
                    ),
                    subtitle: Text(done ? '已完成' : '待完成'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CuteSwitch(
                          value: done,
                          onChanged: (v) => s.toggleTodo(e.$1, v),
                        ),
                        IconButton(
                          icon: Icon(Icons.delete_outline,
                              color: subInk, size: 20),
                          onPressed: () {
                            s.deleteTodo(e.$1);
                            toast(context, '已删除这一件');
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}


/// 成就徽章: 奶油手账贴纸风(方案一), 白纸底+墨线+印章图标,
/// 只在成就图鉴/解锁弹窗出现, 不挂首页消息名字旁。
class AchievementMedal extends StatelessWidget {
  const AchievementMedal(this.def, {super.key, this.unlocked = true});
  final CoupleTitleDef def;
  final bool unlocked;
  @override
  Widget build(BuildContext context) {
    final c = unlocked ? def.color : subInk;
    return Opacity(
      opacity: unlocked ? 1 : 0.55,
      child: Transform.rotate(angle: -0.015, child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFCF4),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ink.withValues(alpha: 0.75), width: 1.8),
          boxShadow: [BoxShadow(color: c.withValues(alpha: 0.22),
              blurRadius: 0, offset: const Offset(2.5, 2.5))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 76, height: 76,
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: c.withValues(alpha: 0.14),
              border: Border.all(color: c, width: 1.8)),
            alignment: Alignment.center,
            child: StickerIcon(def.icon, size: 62, bare: true)),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min, children: [
            Text(def.category, style: TextStyle(color: c, fontSize: 10,
                height: 1.1, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
            Text(def.name, style: TextStyle(color: ink, fontSize: 19,
                height: 1.2, fontWeight: FontWeight.w900)),
          ]),
          if (unlocked) ...[
            const SizedBox(width: 6),
            StickerIcon('star', size: 24, bare: true),
          ],
        ]),
      )),
    );
  }
}

class AchievementsPage extends StatefulWidget {
  const AchievementsPage({super.key});
  @override
  State<AchievementsPage> createState() => _AchievementsPageState();
}
class _AchievementsPageState extends State<AchievementsPage> {
  @override
  void initState() {
    super.initState();
    // 打开成就页实时拉服务端: 双方签到/已领任务/会员徽章都是最新真实进度
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Store.I.syncPartnerCheckins();
      Store.I.syncServerAssets(force: true);
    });
  }
  @override
  Widget build(BuildContext context) => SubPage(
    title: '情侣成就',
    child: ListenableBuilder(listenable: Store.I, builder: (context, _) {
      final s = Store.I;
      const cats = ['打卡','互动','抽奖限定','会员专属'];
      final total = coupleTitleCatalog.length;
      final done = s.unlockedAchievementCount;
      return ListView(padding: const EdgeInsets.all(16), children: [
        clayCard(color: yellowSoft, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const StickerIcon('trophy', size: 58),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('已解锁 $done / $total',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: ink)),
              Text(done == total ? '全部成就都集齐啦' : '还差 ${total - done} 个，慢慢一起完成',
                  style: TextStyle(color: subInk, fontSize: 12)),
            ])),
          ]),
          const SizedBox(height: 12),
          CuteProgressBar(value: total == 0 ? 0 : done / total),
        ])),
        for (final cat in cats) ...[
          const SizedBox(height: 20),
          Row(children: [
            Text(cat, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: ink)),
            const SizedBox(width: 8),
            Text('${coupleTitleCatalog.where((e) => e.category == cat && s.titleUnlocked(e)).length} / ${coupleTitleCatalog.where((e) => e.category == cat).length}',
                style: TextStyle(color: subInk, fontSize: 12, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 10),
          for (final t in coupleTitleCatalog.where((e) => e.category == cat)) ...[
            Builder(builder: (_) {
              final pr = s.achievementProgress(t);
              final unlocked = pr.$1 >= pr.$2;
              final cur = pr.$1.clamp(0, pr.$2);
              return clayCard(
                color: unlocked ? null : cream,
                padding: const EdgeInsets.all(14),
                child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  // 大徽章: 76px 彩圈 + 62px 手绘贴纸图标, 每枚单独设计
                  Opacity(opacity: unlocked ? 1 : 0.55, child: Container(
                    width: 76, height: 76,
                    decoration: BoxDecoration(shape: BoxShape.circle,
                      color: t.color.withValues(alpha: 0.14),
                      border: Border.all(color: t.color, width: 2.4),
                      boxShadow: [BoxShadow(color: t.color.withValues(alpha: 0.25),
                          blurRadius: 0, offset: const Offset(2.5, 2.5))]),
                    alignment: Alignment.center,
                    child: StickerIcon(t.icon, size: 62, bare: true),
                  )),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(t.category, style: TextStyle(color: t.color,
                          fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.1))),
                      Text(unlocked ? '已解锁' : '$cur / ${pr.$2}${pr.$3}',
                          style: TextStyle(color: unlocked ? pink : subInk,
                              fontSize: 13, fontWeight: FontWeight.w900)),
                    ]),
                    Text(t.name, style: TextStyle(color: ink, fontSize: 19,
                        height: 1.25, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 7),
                    CuteProgressBar(value: pr.$2 == 0 ? 0 : cur / pr.$2),
                    const SizedBox(height: 6),
                    Text(unlocked ? '完成：${t.unlock}' : '目标：${t.unlock}（还差 ${pr.$2 - cur}${pr.$3}）',
                        style: TextStyle(color: subInk, fontSize: 12, height: 1.4)),
                  ])),
                ]),
              );
            }),
            const SizedBox(height: 10),
          ],
        ],
        Text('成就只在图鉴里收集展示，不会挂在首页、消息或名字旁边。会员专属成就在会员生效时解锁；抽奖限定成就靠转盘抽中徽章升级。',
          style: TextStyle(color: subInk, fontSize: 12, height: 1.6)),
      ]);
    }));
}

// ---------- 积分抽奖(旋转转盘) ----------

/// 奖品表: (名称, 概率%) 合计100, 与服务端 lottery_draw 一致。
/// 积分期望 3.6 + 次数期望 0.9, 远低于 30 积分换次数成本, 不无限循环;
/// 每日抽奖上限 10 次、换次数上限 5 次, 服务端判定与发奖。
const lotteryPrizes = <(String, int)>[
  ('Aimely Plus 1天', 4),
  ('补签卡1张', 12),
  ('积分20', 18),
  ('差一点点', 34),
  ('主题体验3天', 6),
  ('Aimely Plus 3天', 2),
  ('补签卡2张', 4),
  ('相框体验3天', 6),
  ('双倍积分卡', 5),
  ('成就徽章', 5),
  ('抽奖次数1次', 3),
  ('Aimely Plus 7天', 1),
];
const lotteryCostPoints = 50;

class LotteryPage extends StatefulWidget {
  const LotteryPage({super.key});
  @override
  State<LotteryPage> createState() => _LotteryPageState();
}

class _LotteryPageState extends State<LotteryPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Animation<double>? _anim;
  double _angle = 0; // 转盘累计角度(弧度), 服务端定奖后停到对应格
  bool _spinning = false;
  String _result = '';
  int _lastTick = -1;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))
      ..addListener(() {
        final a = _anim?.value ?? _angle;
        final seg = (a / (2 * pi / lotteryPrizes.length)).floor();
        if (_spinning && seg != _lastTick) {
          _lastTick = seg;
          HapticFeedback.selectionClick();
        }
        setState(() => _angle = a);
      });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _spin() async {
    if (_spinning) return;
    final s = Store.I;
    // 先向服务端抽奖定结果, 动画只负责停到那一格, 客户端改不了奖
    final prize = await s.lotteryServer();
    if (!mounted) return;
    if (prize < 0) {
      toast(context, s.lastServerMsg);
      return;
    }
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    const seg = 2 * pi / 12;
    // 第 i 格中心初始在正上方顺时针 i*30°, 转 -i*30° 后正对指针
    final targetMod = (-prize * seg) % (2 * pi);
    final currentMod = _angle % (2 * pi);
    var delta = (targetMod - currentMod) % (2 * pi);
    if (delta < 0.01) delta += 2 * pi;
    final turns = reduceMotion ? 0 : 6 * 2 * pi;
    _ctrl.duration = Duration(milliseconds: reduceMotion ? 700 : 4200);
    _anim = Tween(begin: _angle, end: _angle + turns + delta).animate(
        CurvedAnimation(parent: _ctrl, curve: Curves.easeOutQuint));
    setState(() {
      _spinning = true;
      _result = '';
      _lastTick = -1;
    });
    HapticFeedback.mediumImpact();
    await _ctrl.forward(from: 0);
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _spinning = false;
      _result = prize == 3
          ? '差一点点就中啦，好运正在路上，明天打卡攒够积分再来试试'
          : '抽中 ${lotteryPrizes[prize].$1}，已到账';
    });
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '积分抽奖',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          final wheelSize = min(MediaQuery.of(context).size.width - 48, 340.0);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: purpleSoft,
                child: Column(
                  children: [
                    Text('当前 ${s.points} 积分 · 抽奖次数 ${s.lotteryTickets} 次',
                        style: TextStyle(fontSize: 17, height: 1.3, fontWeight: FontWeight.w900, color: ink)),
                    const SizedBox(height: 6),
                    Text('每次抽奖消耗 $lotteryCostPoints 积分；有抽奖次数时优先使用。今日已抽 ${s.lotteryDrawsToday}/10 次。',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
                    if (s.doubleCards > 0 || s.coupleTitle.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text([
                        if (s.coupleTitle.isNotEmpty) '成就徽章「${s.coupleTitle}」',
                        if (s.doubleCards > 0) '双倍积分卡 ${s.doubleCards} 张',
                      ].join(' · '),
                          style: TextStyle(color: subInk, fontSize: 12, fontWeight: FontWeight.w800)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Center(
                child: Semantics(
                  label: _spinning ? '转盘转动中' : '积分抽奖转盘，共12个奖品',
                  child: SizedBox(
                    width: wheelSize,
                    height: wheelSize + 18,
                    child: Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        Positioned(
                          top: 14,
                          child: Transform.rotate(
                            angle: _angle,
                            child: SizedBox(
                              width: wheelSize, height: wheelSize,
                              child: Stack(children: [
                                CustomPaint(size: Size(wheelSize, wheelSize),
                                    painter: _WheelPainter()),
                                // 每格手绘贴纸图标(白圆章), 与扇区一起转
                                for (var i = 0; i < 12; i++)
                                  Positioned(
                                    left: wheelSize / 2 +
                                        cos(-pi / 2 + i * 2 * pi / 12) * wheelSize * 0.385 - 27,
                                    top: wheelSize / 2 +
                                        sin(-pi / 2 + i * 2 * pi / 12) * wheelSize * 0.385 - 27,
                                    child: Container(
                                      width: 54, height: 54,
                                      decoration: BoxDecoration(
                                        color: Colors.white, shape: BoxShape.circle,
                                        border: Border.all(color: ink.withValues(alpha: 0.55), width: 1.6),
                                        boxShadow: [BoxShadow(color: ink.withValues(alpha: 0.12),
                                            blurRadius: 6, offset: const Offset(0, 3))],
                                      ),
                                      alignment: Alignment.center,
                                      child: StickerIcon(_WheelPainter._icons[i],
                                          size: 44, bare: true),
                                    ),
                                  ),
                              ]),
                            ),
                          ),
                        ),
                        // 指针: 手绘小爱心压在正上方, 微歪是贴纸签名
                        Transform.rotate(
                          angle: -0.08,
                          child: Container(
                            width: 58, height: 58,
                            decoration: BoxDecoration(
                              color: Colors.white, shape: BoxShape.circle,
                              border: Border.all(color: pink, width: 3),
                              boxShadow: [BoxShadow(color: pink.withValues(alpha: 0.4), blurRadius: 14, offset: const Offset(0, 6))],
                            ),
                            child: const Center(child: StickerIcon('heart', size: 30, bare: true)),
                          ),
                        ),
                        Positioned(
                          top: 14 + wheelSize / 2 - 42,
                          child: GestureDetector(
                            onTap: _spinning ? null : _spin,
                            child: AnimatedScale(
                              scale: _spinning ? 0.94 : 1,
                              duration: const Duration(milliseconds: 260),
                              curve: Curves.easeOutBack,
                              child: Container(
                                width: 84, height: 84,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(colors: [cutePink2, pink]),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 4),
                                  boxShadow: [BoxShadow(color: pink.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 9))],
                                ),
                                alignment: Alignment.center,
                                child: Text(_spinning ? '转动中' : '开始\n抽奖',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.25, fontWeight: FontWeight.w900)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.92, end: 1.0).animate(
                        CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
                    child: child,
                  ),
                ),
                child: _result.isEmpty
                    ? const SizedBox(key: ValueKey('empty'), height: 4)
                    : KeyedSubtree(
                        key: ValueKey(_result),
                        child: clayCard(
                        color: yellowSoft,
                        child: Text(_result,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w900, color: ink)),
                      )),
              ),
              const SizedBox(height: 16),
              Text(
                '规则：奖品含 Aimely Plus 天数、补签卡、积分、主题/相框体验、双倍积分卡、成就徽章与抽奖次数，抽中立即到账；'
                'Aimely Plus 天数两个人一起生效。概率：${lotteryPrizes.map((e) => '${e.$1} ${e.$2}%').join('、')}。'
                '积分可通过每日双人打卡获得，30积分可先换抽奖次数（直接抽50积分一次，每日换次数上限5次、抽奖上限10次）；'
                '已有抽奖次数时优先使用。积分仅限 Aimely 内使用，不可提现或转让。',
                style: TextStyle(color: subInk, fontSize: 12, height: 1.6),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 方案一奶油手账转盘: 纸盘白底+墨线描边+低饱和四色+印章图标+水平文字
class _WheelPainter extends CustomPainter {
  static const _labels = ['Plus\n1天','补签卡\n×1','积分\n20','差一点','主题\n3天','Plus\n3天','补签卡\n×2','相框\n3天','双倍\n积分','成就\n徽章','次数\n×1','Plus\n7天'];
  static const _icons = ['crown','ticket','coin','heart','photo','crown','ticket','photo','bolt','trophy','wheel','crown'];
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero); final r = size.width / 2;
    const seg = 2 * pi / 12;
    final fills = [Color(0xFFFFE9EF),Color(0xFFFFF4D8),Color(0xFFE7F3E4),Color(0xFFE3EEF9)];
    // 柔影 + 白贴纸边 + 粉描边
    canvas.drawCircle(center + const Offset(0,8), r-4, Paint()..color=pink.withValues(alpha:.22)..maskFilter=const MaskFilter.blur(BlurStyle.normal,16));
    canvas.drawCircle(center, r-2, Paint()..color=Colors.white);
    canvas.drawCircle(center, r-2, Paint()..color=ink.withValues(alpha:.78)..style=PaintingStyle.stroke..strokeWidth=2.4);
    for (var i=0;i<12;i++) {
      final start=-pi/2+i*seg-seg/2;
      final rect=Rect.fromCircle(center:center,radius:r-10);
      canvas.drawArc(rect,start,seg,true,Paint()..color=fills[i%4]);
      canvas.drawArc(rect,start,seg,true,Paint()..color=Colors.white..style=PaintingStyle.stroke..strokeWidth=4);
      // 小圆点钉, 只一圈, 干净
      final mid=-pi/2+i*seg;
      
      // 文字沿半径, 大字少字
      // 文字保持水平(方案一), 不用歪头看
      final tp=TextPainter(text:TextSpan(text:_labels[i],style:TextStyle(color:ink,fontSize:13.5,height:1.12,fontWeight:FontWeight.w900,fontFamily:'ZCOOLKuaiLe')),textDirection:TextDirection.ltr,textAlign:TextAlign.center)..layout(maxWidth:58);
      final pos=center+Offset(cos(mid)*r*0.52,sin(mid)*r*0.52);
      tp.paint(canvas,Offset(pos.dx-tp.width/2,pos.dy-tp.height/2));
    }
    canvas.drawCircle(center,r*0.30,Paint()..color=const Color(0xFFFFF9F1));
    canvas.drawCircle(center,r*0.30,Paint()..color=pinkSoft..style=PaintingStyle.stroke..strokeWidth=4);
  }
  @override bool shouldRepaint(covariant CustomPainter old)=>false;
}

// ---------- 隐私政策 / 用户协议 / 会员条款 / 隐私与权限 ----------

const aimelyLegalVersion = '2027-01-01';

const aimelyPrivacyPolicy = '''
Aimely 隐私政策（版本 $aimelyLegalVersion）

运营者：小方块信息技术工作室。
联系方式：官方 QQ 群 1109731425，或 App 内「联系客服」。

一、我们收集什么
1. 账号信息：邮箱、密码（加密存储，我们看不到明文）、昵称、身份、生日、城市、个性签名、头像。使用 QQ 登录时，我们经腾讯 QQ 互联取得你的 QQ 账号标识（openid）用于登录与账号绑定，不读取你的 QQ 好友、聊天记录。
2. 双人空间内容：绑定关系、聊天与报备消息、签到、纪念日、日记、愿望、相册缩略图、游戏与心情记录。
3. 经双方同意后才同步的信息：位置与轨迹、电量、步数、WiFi 名称、天气、手机打开/关闭与使用时长。
4. Aimely Plus 敏感功能（双方同意且会员生效才同步）：App 使用统计（应用名、次数、时长、活动时间线）、通话记录（有备注显示备注名与尾号，无备注显示全部号码；仅双方同意且 Aimely Plus 生效时经自有服务器同步，任一方关闭立即停止）、定位提醒、远程锁屏、实时截屏、录音播报。
5. 交易信息：会员套餐、到期时间、订单与退款记录。支付由支付宝/微信处理，我们不保存你的支付密码和完整银行卡号。
6. 设备与日志：App 版本、崩溃与安全日志，用于排障和防刷。

二、为什么收集
只用于提供双人同步、会员权益、客服与安全风控。我们不出售个人信息，不把你的双人内容用于广告定向。

三、敏感权限怎么开、怎么关
定位、使用情况访问、通话记录、录音、录屏、设备管理员等系统权限，只在你第一次打开对应功能时申请；双人共享还要双方都在 App 内同意，任一方关闭开关立即失效，服务端也会拒绝继续同步。关闭后历史共享数据可在「我的 → 隐私与权限」删除。

四、保存多久
同步消息服务端保留不超过 7 天；功能事件保留不超过 30 天；账号资料在账号存续期间保存；交易记录按法律法规要求保存。申请注销后进入 7 天冷静期：立即解除情侣绑定、停止双人同步，会员与积分冻结；冷静期内重新登录可取消注销；冷静期满后账号与关联数据级联删除，依法须保留的交易记录除外。冷静期内数据仍保留，期满删除不可恢复。

五、你的权利
你可查看和修改资料、关闭任一共享开关、删除我的共享数据、注销账号。注销冷静期满后成就、积分、会员与绑定关系作废且不可恢复；有未处理完的退款时不能申请注销，请先联系客服处理。

六、未成年人
Aimely 面向成年人情侣用户。未满 18 周岁请在监护人同意和指导下使用，不要开启敏感共享功能。

七、政策更新
政策变更会在 App 内提示，重大变更需重新同意后继续使用。继续使用即视为接受更新后的政策。
''';

const aimelyUserAgreement = '''
Aimely 用户协议（版本 $aimelyLegalVersion）

1. Aimely 是双人自愿共享的情侣空间。所有共享功能必须双方知情同意，禁止未经对方同意偷偷安装、开启或查看对方信息；因此产生的纠纷由使用者自行承担。
2. 基础功能免费；App 使用统计、通话记录、定位提醒、远程锁屏、实时截屏、录音播报、近 7 天轨迹等为 Aimely Plus 权益。
3. 积分仅限 Aimely 内使用，不可提现、转让或兑换现金。抽奖概率在抽奖页公示，每日抽奖与兑换有上限，作弊刷分可被回收并封禁。
4. 禁止利用本服务骚扰、跟踪、诈骗或从事违法活动；我们可对违规账号限制或封禁，并保留申诉入口。
5. 服务按现状提供，网络、系统权限与手机厂商后台策略可能影响同步及时性；重要事项请勿只依赖本 App 提醒。
6. 协议变更会在 App 内提示；不同意变更可停止使用并注销账号。
''';

const aimelyMemberTerms = '''
Aimely Plus 会员服务条款（版本 $aimelyLegalVersion）

1. 套餐：Aimely 初心月 ¥12/30 天、Aimely 心动季 ¥30/90 天、Aimely 四季 ¥98/365 天。一人开通，绑定的两个人一起生效；续费从现有到期日顺延叠加。无自动续费，不会偷偷扣款。
2. 权益：App 使用统计、通话记录、定位提醒、远程锁屏、实时截屏、录音播报、近 7 天轨迹回放、专属主题与相框、签到积分双倍、补签免费。敏感功能仍需双方同意，会员到期后自动停用，基础聊天、签到与基础定位不受影响。
3. 退款：付了没到账或重复支付，联系客服核对后补对应天数；想退款按剩余天数比例退（应退 = 实付 × 剩余天数 ÷ 套餐总天数），退款后剩余天数同步回收。申请到「我的 → 联系客服」点上方「微信客服」，在微信里回复「转人工」，提供注册邮箱和订单号/付款截图。
4. 积分兑换与抽奖开通的会员天数与付费会员权益相同，积分本身不可退现金。
''';

class LegalPage extends StatelessWidget {
  const LegalPage({super.key, required this.title, required this.body});
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => SubPage(
        title: title,
        // 滚动修复(2026-12-21 真机视频): SelectableText 会抢走
        // 垂直拖动手势做文本选择, 整页长文压在它上面就滑不上去。
        // 改普通 Text, 手势全归 ListView; 显式 AlwaysScrollable +
        // 滚动条, 隐私政策/用户协议/会员条款三页一起生效。
        child: Scrollbar(
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                child: Text(body.trim(),
                    style: TextStyle(color: ink, height: 1.7, fontSize: 14)),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      );
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  Future<void> _confirm(BuildContext context, String title, String body,
      Future<void> Function() action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认')),
        ],
      ),
    );
    if (ok == true) await action();
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '隐私与权限',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          Widget row(String icon, String title, String sub, VoidCallback onTap) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: clayCard(
                  onTap: onTap,
                  child: Row(children: [
                    StickerIcon(icon, size: 46),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: ink)),
                          const SizedBox(height: 3),
                          Text(sub,
                              style: TextStyle(
                                  color: subInk, fontSize: 12, height: 1.4)),
                        ],
                      ),
                    ),
                    const StickerIcon('chevron', size: 26, bare: true),
                  ]),
                ),
              );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              clayCard(
                color: greenSoft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('双人共享同意状态',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: ink)),
                    const SizedBox(height: 6),
                    Text('敏感功能需双方同意且 Aimely Plus 生效；任一方关闭立即失效。',
                        style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
                    const SizedBox(height: 10),
                    for (final k in Store.consentKeys)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    s.consentNeedsMember(k) ? '$k · Plus' : k,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800)),
                                Text(Store.consentDesc[k] ?? '',
                                    style: TextStyle(
                                        color: subInk, fontSize: 11)),
                              ],
                            ),
                          ),
                          Text(s.consentLabel(k),
                              style: TextStyle(color: subInk, fontSize: 11)),
                          Switch(
                            value: s.toggles[k] ?? false,
                            onChanged: (v) => s.setConsent(k, v),
                          ),
                        ]),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const SystemAuthSection(),
              const SizedBox(height: 6),
              row('book', '隐私政策', '收集什么、为什么收集、保存多久、怎么删除',
                  () => push(context, const LegalPage(
                      title: '隐私政策', body: aimelyPrivacyPolicy))),
              row('stamp', '用户协议', '双方自愿共享、积分与抽奖规则、违规处理',
                  () => push(context, const LegalPage(
                      title: '用户协议', body: aimelyUserAgreement))),
              row('crown', '会员服务条款', '套餐价格、权益、到期停用与退款规则',
                  () => push(context, const LegalPage(
                      title: '会员服务条款', body: aimelyMemberTerms))),
              const SizedBox(height: 6),
              row('trash', '删除我的共享数据', '删同步消息、功能事件、围栏、同意与签到，账号保留',
                  () => _confirm(context, '删除我的共享数据',
                      '将删除服务端保存的你的同步消息、功能事件、定位提醒、同意状态与签到记录，账号和会员保留。此操作不可恢复，确认删除吗？',
                      () async {
                    final msg = await s.deleteMyData();
                    if (context.mounted) toast(context, msg);
                  })),
              row('brokenHeart', '注销账号', '7 天冷静期后删除账号，成就积分会员作废',
                  () => _confirm(context, '注销账号',
                      '申请后立即解除绑定、停止同步，会员与积分冻结；7 天冷静期内重新登录可取消注销，期满账号、成就、积分与会员全部删除作废且不可恢复。有未处理完的退款将无法申请。确认申请注销吗？',
                      () async {
                    final msg = await s.deleteMyAccount();
                    if (context.mounted) toast(context, msg);
                  })),
              const SizedBox(height: 8),
              Text('协议版本 $aimelyLegalVersion · 运营者：小方块信息技术工作室',
                  style: TextStyle(color: subInk, fontSize: 12, height: 1.5)),
            ],
          );
        },
      ),
    );
  }
}


// ---------- 关于与开源许可(简洁版) ----------

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const _components = <(String, String, String)>[
    ('Flutter / Dart', 'BSD 3-Clause', 'App 框架'),
    ('Supabase Flutter', 'MIT', '邮箱登录 · 会员兑换 · 欢迎邮件'),
    ('video_player', 'BSD 3-Clause', '一起看片播放'),
    ('web_socket_channel', 'BSD 3-Clause', '双人同步通道'),
    ('http', 'BSD 3-Clause', '检查更新'),
    ('shared_preferences', 'BSD 3-Clause', '本地保存'),
    ('geolocator', 'MIT', '定位'),
    ('高德地图 Android SDK', '高德开放平台服务协议', '实时定位 · 轨迹地图'),
    ('battery_plus / network_info_plus', 'BSD 3-Clause', '电量 · WiFi 名称'),
    ('permission_handler', 'MIT', '系统权限'),
    ('url_launcher / android_intent_plus', 'BSD 3-Clause / MIT', '打开链接 · 系统设置'),
    ('image_picker / path_provider', 'Apache 2.0 / BSD 3-Clause', '选图 · 本地存图'),
    ('image', 'MIT', '照片压缩与缩略图'),
    ('pedometer', 'MIT', '步数读取'),
    ('站酷快乐体 ZCOOL KuaiLe', 'SIL OFL 1.1', '字体'),
    ('Noto Sans SC', 'SIL OFL 1.1', '字体'),
    ('Blender Foundation 开源电影', 'CC-BY', '一起看片预置片源'),
  ];

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: '关于与开源许可',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          clayCard(
            color: pinkSoft,
            child: Column(
              children: [
                ClipRRect(borderRadius: BorderRadius.circular(22),
                    child: Image.asset('assets/icon.png', width: 84, height: 84)),
                SizedBox(height: 8),
                Text('Aimely',
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: ink)),
                SizedBox(height: 4),
                Text('版本 v$appVersion',
                    style: TextStyle(color: subInk)),
                SizedBox(height: 6),
                Text('感谢以下开源组件与字体。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: subInk, fontSize: 12, height: 1.6)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          clayCard(
            color: greenSoft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('小方块信息技术工作室',
                    style: TextStyle(
                        fontSize: 17,
                        height: 1.3,
                        fontWeight: FontWeight.w900,
                        color: ink)),
                SizedBox(height: 6),
                Text('用技术连接世界 · 让创意成就可能',
                    style: TextStyle(color: subInk, height: 1.5)),
                SizedBox(height: 6),
                Text('官方 QQ 群：1109731425',
                    style: TextStyle(color: subInk, height: 1.5)),
                Text('客服邮箱：2991792152@qq.com',
                    style: TextStyle(color: subInk, height: 1.5)),
                Text('来群里反馈问题、提想法，第一时间收到新版本消息。',
                    style: TextStyle(
                        color: subInk, fontSize: 12, height: 1.5)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: CuteButton(
              onPressed: () async {
                final ok = await launchUrl(
                  Uri.parse(
                      'mqqapi://card/show_pslcard?src_type=internal&version=1&uin=1109731425&card_type=group&source=qrcode'),
                  mode: LaunchMode.externalApplication,
                );
                if (!ok && context.mounted) {
                  await Clipboard.setData(
                      const ClipboardData(text: '1109731425'));
                  if (context.mounted) {
                    toast(context, '没拉起 QQ，群号 1109731425 已复制');
                  }
                }
              },
              icon: 'group',
              child: const Text('一键加官方 QQ 群'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: CuteButton(
              secondary: true,
              onPressed: () async {
                final ok = await launchUrl(
                  Uri.parse('mailto:2991792152@qq.com?subject=Aimely%20%E5%8F%8D%E9%A6%88'),
                  mode: LaunchMode.externalApplication,
                );
                if (!ok && context.mounted) {
                  await Clipboard.setData(
                      const ClipboardData(text: '2991792152@qq.com'));
                  if (context.mounted) toast(context, '客服邮箱已复制');
                }
              },
              icon: 'mail',
              child: const Text('客服邮箱 2991792152@qq.com'),
            ),
          ),
          const SizedBox(height: 14),
          clayCard(
            color: yellowSoft,
            onTap: () => launchUrl(Uri.parse(aimelyHomeUrl),
                mode: LaunchMode.externalApplication),
            child: Row(
              children: [
                StickerIcon('globe', size: 54),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Aimely 产品主页',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: ink)),
                      Text('点开下载与介绍',
                          style: TextStyle(color: subInk, fontSize: 12)),
                    ],
                  ),
                ),
                StickerIcon('chevron', size: 26, bare: true),
              ],
            ),
          ),
          const SizedBox(height: 14),
          CuteGroup(
            children: [
              for (final c in _components)
                CuteListTile(
                  title: Text(c.$1),
                  subtitle: Text('${c.$3} · ${c.$2}'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const SizedBox(height: 14),
          Text(
            '各组件完整许可文本随其官方仓库与 pub.dev 页面分发；字体许可为 SIL Open Font License 1.1，可免费商用与再分发（不可单独出售字体本身）。',
            style: TextStyle(color: subInk, fontSize: 12, height: 1.6),
          ),
        ],
      ),
    );
  }
}

// ---------- Aimely Plus / 365双人打卡 / 支付入口 ----------
class _CheckinHomeCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return clayCard(
      color: yellowSoft,
      onTap: () => push(context, const CheckinPage()),
      child: Row(children: [
        const StickerIcon('stamp', size: 58),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('365天双人打卡',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
            Text(
              s.bound
                  ? '连续 ${s.coupleStreak} 天 · 我${s.checkedToday ? '已签' : '未签'} / Ta${s.partnerCheckedToday ? '已签' : '未签'} · ${s.points}积分'
                  : '绑定另一半后双方签到，满365天兑520积分',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.4),
            ),
          ]),
        ),
        CuteButton(
          // 已签到禁用: 状态以服务端同步的 myCheckins 为准, 不再可点
          onPressed: s.checkedToday ? null : () {
            if (!s.bound) { push(context, const BindPage()); return; }
            s.checkInServer().then((m) { if (context.mounted) toast(context, m); });
          },
          child: Text(!s.bound ? '先绑定' : (s.checkedToday ? '已签到' : '签到')),
        ),
      ]),
    );
  }
}

class _MemberHomeCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    // 显示会员卡就拉一次服务端资产 (内部节流): 后台直送/兑换后切到我的页即到账
    s.syncServerAssets();
    return clayCard(
      color: purpleSoft,
      onTap: () => push(context, const MemberPage()),
      child: Row(children: [
        const StickerIcon('crown', size: 58),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.isMember ? 'Aimely Plus 生效中' : '开通 Aimely Plus',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
            Text(
                s.memberExpiringSoon
                    ? '还剩 ${s.memberDaysLeft} 天到期，点这里续费'
                    : s.memberExpired
                        ? 'Aimely Plus 已到期，点这里续费'
                        : s.isMember
                            ? s.memberLabel
                            : '开通享补签免费 · 积分双倍',
                style: TextStyle(
                    color: (s.memberExpiringSoon || s.memberExpired)
                        ? pink
                        : subInk,
                    fontSize: 12,
                    fontWeight: (s.memberExpiringSoon || s.memberExpired)
                        ? FontWeight.w800
                        : FontWeight.normal)),
          ]),
        ),
        const StickerIcon('chevron', size: 26, bare: true),
      ]),
    );
  }
}

class CheckinPage extends StatefulWidget {
  const CheckinPage({super.key});
  @override
  State<CheckinPage> createState() => _CheckinPageState();
}
class _CheckinPageState extends State<CheckinPage> {
  @override
  void initState() {
    super.initState();
    // 打开打卡页实时拉服务端双方签到, 按钮已签到状态与连续天数同步最新
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Store.I.syncPartnerCheckins();
      Store.I.syncServerAssets(force: true);
    });
  }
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
                CuteProgressBar(value: s.streakInCycle / 365),
                const SizedBox(height: 8),
                Text('第${s.checkinCycle + 1}年 · 本轮 ${s.streakInCycle}/365 天 · 距下一个里程碑 ${s.nextMilestoneDay} 天还差 ${s.nextMilestoneDay - s.streakInCycle} 天 · 补签卡 ${s.makeupCards} 张',
                    style: TextStyle(color: subInk, fontSize: 12)),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Column(children: [
                    CuteAvatar(
                        name: s.me.isEmpty ? '我' : s.me,
                        blue: true,
                        imageBytes: s.myAvatarBytes),
                    const SizedBox(height: 6),
                    Text(s.checkedToday ? '我已签到' : '我未签到',
                        style: TextStyle(fontWeight: FontWeight.w800, color: ink)),
                  ])),
                  const StickerIcon('heart', size: 40, bare: true),
                  Expanded(child: Column(children: [
                    CuteAvatar(
                        name: s.bound && s.ta.isNotEmpty ? s.ta : '?',
                        imageBytes: s.partnerAvatarBytes, online: s.bound && s.partnerOnline),
                    const SizedBox(height: 6),
                    Text(!s.bound ? '未绑定' : (s.partnerCheckedToday ? 'Ta已签到' : 'Ta未签到'),
                        style: TextStyle(fontWeight: FontWeight.w800, color: ink)),
                  ])),
                ]),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CuteButton(
                    onPressed: s.checkedToday ? null : () {
                      if (!s.bound) { push(context, const BindPage()); return; }
                      s.checkInServer().then((m) { if (context.mounted) toast(context, m); });
                    },
                    icon: 'stamp',
                    child: Text(!s.bound ? '先绑定另一半' : (s.checkedToday ? '今天已签到' : '今日签到')),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: CuteButton(
                    secondary: true,
                    onPressed: () {
                      if (!s.bound) { push(context, const BindPage()); return; }
                      s.makeupServer().then((m) { if (context.mounted) toast(context, m); });
                    },
                    child: Text(s.isMember ? '补签昨天(Aimely Plus 免费)' : '补签昨天(卡/50积分)'),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${now.year}年${now.month}月打卡日历',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 6),
              Text('粉=双方都签 · 黄=只有一方签', style: TextStyle(color: subInk, fontSize: 12)),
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
                      final bg = mine && ta ? Store.I.themeAccent : (mine || ta ? yellowSoft : Colors.white);
                      return Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: bg, shape: BoxShape.circle,
                          border: Border.all(color: ink.withValues(alpha: 0.55), width: 1.6),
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
              Text('里程碑奖励',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 8),
              for (final e in Store.milestones.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    StickerIcon(s.milestoneClaimed(e.key) ? 'check' : 'trophy',
                        size: 30, bare: true),
                    const SizedBox(width: 8),
                    Expanded(child: Text('连续${e.key}天 +${e.value}积分',
                        style: TextStyle(color: ink))),
                    CuteTag(Text(s.milestoneClaimed(e.key) ? '本轮已发放' : '未达成')),
                  ]),
                ),
              const SizedBox(height: 8),
              Text('365天不是终点：满365天自动发放 +520 积分，第366天自动开启第2年新一轮，7/30/100/365天里程碑每轮重新发放，累计天数不清零。卸载重装后登录同一账号，积分和会员在服务端，不会丢。',
                  style: TextStyle(color: subInk, fontSize: 12)),
            ])),
            const SizedBox(height: 14),
            clayCard(color: purpleSoft, child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('积分能换什么',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 4),
              Text('当前 ${s.points} 积分 · 补签卡 ${s.makeupCards} 张 · 抽奖次数 ${s.lotteryTickets} 次',
                  style: TextStyle(color: subInk, fontSize: 12)),
              const SizedBox(height: 12),
              _exchangeRow(context, '抽奖次数 ×1', '30 积分 · 比直接抽省20积分',
                  () => s.exchangeServer('lottery').then((m) { if (context.mounted) toast(context, m); })),
              _exchangeRow(context, '补签卡 ×1', '50 积分 · 立即到账，断签时补昨天',
                  () => s.exchangeServer('makeup').then((m) { if (context.mounted) toast(context, m); })),
              _exchangeRow(context, 'Aimely Plus 30天', '520 积分 · 兑换后立即开通，两个人一起生效',
                  () => s.exchangeServer('month').then((m) { if (context.mounted) toast(context, m); })),
              const SizedBox(height: 4),
              Text('积分来源：每日签到 +5（Aimely Plus +10），双方齐签 +10（Aimely Plus +20），里程碑 7/30/100/365 天分别 +70/+150/+300/+520，每365天一轮循环发放。积分仅限 Aimely 内使用。',
                  style: TextStyle(color: subInk, fontSize: 12, height: 1.6)),
              const SizedBox(height: 12),
              Text('抽奖入口只在「活动中心」一处，换好次数去那里转转盘。',
                  style: TextStyle(color: subInk, fontSize: 12)),
            ])),
            const SizedBox(height: 14),
            Text(
              '双方每天都签到才计连续天数；断签可用补签卡、50积分或 Aimely Plus 免费补昨天。'
              '积分兑换顺序：30分换抽奖次数、50分换补签卡、520分换 Aimely Plus。积分仅限 Aimely 内使用。',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.6),
            ),
          ]);
        },
      ),
    );
  }
  Widget _exchangeRow(
          BuildContext context, String title, String sub, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontWeight: FontWeight.w900, color: ink)),
              Text(sub,
                  style: TextStyle(color: subInk, fontSize: 12)),
            ],
          )),
          CuteButton(onPressed: onTap, child: const Text('兑换')),
        ]),
      );
  Widget _bigNum(String v, String label) => Column(children: [
        Text(v, style: TextStyle(fontSize: 30, height: 1.3, fontWeight: FontWeight.w900, color: ink)),
        Text(label, style: TextStyle(color: subInk, fontSize: 12)),
      ]);
}

class MemberPage extends StatefulWidget {
  const MemberPage({super.key});
  @override
  State<MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<MemberPage> with WidgetsBindingObserver {
  String _plan = 'quarter';
  Timer? _memberTimer;
  DateTime? _wechatPayBefore;
  bool _awaitingWechatPay = false;
  bool _checkingWechatReturn = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 打开会员页先拉服务端资产: 后台直送的会员直接显示, 不用输兑换码
    Store.I.syncServerAssets(force: true);
    // 停在会员页也实时更新: 后台补天数/回收/支付到账 5 秒内自动显示, 不用退出重进
    _memberTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) Store.I.syncServerAssets(force: true);
    });
  }
  final _redeemCtrl = TextEditingController();
  bool _redeeming = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _memberTimer?.cancel();
    _redeemCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从微信小程序付款后切回 App: 立刻并连续查服务端会员, 到账弹窗确认。
    // 明文 Scheme 没有支付回调, 只认服务端 memberUntil 真增加, 不凭跳转猜成功。
    if (state == AppLifecycleState.resumed && _awaitingWechatPay) {
      _checkWechatReturn();
    }
  }

  Future<void> _checkWechatReturn() async {
    if (_checkingWechatReturn) return;
    _checkingWechatReturn = true;
    try {
      for (var i = 0; i < 7 && mounted && _awaitingWechatPay; i++) {
        await Store.I.syncServerAssets(force: true);
        final now = Store.I.memberUntil;
        final before = _wechatPayBefore;
        if (now != null && (before == null || now.isAfter(before))) {
          _awaitingWechatPay = false;
          _payDialog('微信支付成功',
              'Aimely Plus 已自动开通同步，两个人一起生效。${Store.I.memberLabel}。');
          return;
        }
        if (i < 6) await Future.delayed(const Duration(seconds: 5));
      }
      // 约30秒还没到账不判失败: 保留会员页5秒轮询, 用户可能只是去微信没付款。
      if (mounted && _awaitingWechatPay) {
        toast(context, '已回 Aimely，正在同步会员；刚付款请稍等片刻，不要重复付款');
      }
    } finally {
      _checkingWechatReturn = false;
    }
  }

  Future<void> _redeem() async {
    final code = _redeemCtrl.text.trim();
    if (code.isEmpty) {
      _payDialog('兑换码', '先输入兑换码再点兑换哦。');
      return;
    }
    if (!Store.I.loggedIn) {
      _payDialog('兑换码', '请先到「我的 → 账号与登录」登录，再回来兑换。');
      return;
    }
    if (!Store.I.bound) {
      _payDialog('兑换码', '请先绑定另一半，Aimely Plus 是开通给你们两个人的。');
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
          _payDialog('兑换成功', '${data['message'] ?? 'Aimely Plus 已开通'}，你们两个人都生效啦。');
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
    'month': ('Aimely 初心月', '¥12', '月卡·30天'),
    'quarter': ('Aimely 心动季', '¥30', '季卡·90天·约10/月'),
    'year': ('Aimely 四季', '¥98', '年卡·365天·约8.2/月'),
  };

  // 微信走收款小程序明文 Scheme；支付宝走服务端签名订单串 + 官方 SDK。
  // 私钥只放 Cloudflare Worker，绝不进 App；服务端回调验真后开通会员。
  // workers.dev 国内连不上，支付接口在 Supabase Edge Function（supabase.co）
  static const _payApiBase =
      'https://jduouhfpbcocthcgrvhd.supabase.co/functions/v1/aimely-pay';
  static const _alipayChannel =
      MethodChannel('com.xiaofangkuai.couple_space/alipay');
  bool _paying = false;

  Future<void> _pay(String channel) async {
    if (_paying) return;
    final plan = _plans[_plan]!;
    if (!Store.I.loggedIn) {
      _payDialog('$channel支付', '请先到「我的 → 账号与登录」登录，再回来开通。');
      return;
    }
    if (!Store.I.bound) {
      _payDialog('$channel支付', '请先绑定另一半，Aimely Plus 是开通给你们两个人的。');
      return;
    }
    if (channel == '支付宝') {
      await _payAlipay(plan);
      return;
    }
    // 明文 URL Scheme 拉起已发布的「小方块Aimely会员」小程序正式版，
    // 在小程序内走微信虚拟支付（安卓微信支付 / iOS Apple 支付）。
    // 前提：MP 后台「账号设置→基本设置→隐私与安全→明文Scheme拉起此小程序」
    // 已声明 pages/order/order；未声明时微信会拒绝拉起。
    // query 带情侣码与套餐，订单页自动预填，用户确认后点立即开通。
    final query = Uri.encodeQueryComponent(
        'coupleCode=${Store.I.syncCode}&plan=$_plan');
    // path 不能 encodeQueryComponent：斜杠编成 %2F 后微信按字面找页面，
    // 报「当前页面无法访问」。官方示例 path 原样拼接，只编码 query。
    final uri = Uri.parse(
        'weixin://dl/business/?appid=wxdeba6931130eaed3'
        '&path=pages/order/order&query=$query&env_version=release');
    _wechatPayBefore = Store.I.memberUntil;
    _awaitingWechatPay = true;
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      _awaitingWechatPay = false;
      // 拉起失败给可走通的兜底: 复制情侣码, 用户手动搜小程序也能填码开通。
      await Clipboard.setData(ClipboardData(text: Store.I.syncCode));
      if (mounted) {
        _payDialog(
          '微信支付 · ${plan.$1} ${plan.$2}',
          '没能打开微信小程序，没有扣款。情侣码 ${Store.I.syncCode} 已复制：请确认已安装微信，或在微信里搜索「小方块Aimely会员」，粘贴情侣码选 ${plan.$1} 开通。付款后回到 Aimely 会自动同步会员。',
        );
      }
    }
  }

  Future<void> _payAlipay((String, String, String) plan) async {
    setState(() => _paying = true);
    try {
      final res = await http
          .post(
            Uri.parse('$_payApiBase/alipay/create'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'plan': _plan, 'coupleCode': Store.I.syncCode}),
          )
          .timeout(const Duration(seconds: 20));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['ok'] != true || (data['orderInfo'] as String? ?? '').isEmpty) {
        if (mounted) {
          _payDialog('支付宝支付 · ${plan.$1} ${plan.$2}',
              '${data['msg'] ?? '支付宝下单失败，没有扣款，稍后重试。'}');
        }
        return;
      }
      final result = await _alipayChannel.invokeMapMethod<String, String>(
        'pay',
        {'orderInfo': data['orderInfo'], 'appId': data['appId'] ?? ''},
      );
      final status = result?['resultStatus'] ?? '';
      if (status == '9000') {
        // SDK 成功后自动查单补开通+实时拉取, 轮询到到账为止(约30秒),
        // 回调没到也靠查单自动补天数, 不用找客服手动补。
        final before = Store.I.memberUntil;
        var confirmed = false;
        for (var i = 0; i < 6; i++) {
          await http
              .post(Uri.parse('$_payApiBase/alipay/query'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({'orderNo': data['orderNo']}))
              .timeout(const Duration(seconds: 20))
              .catchError((_) => http.Response('{}', 200));
          await Store.I.syncServerAssets(force: true);
          final now = Store.I.memberUntil;
          if (now != null && (before == null || now.isAfter(before))) {
            confirmed = true;
            break;
          }
          await Future.delayed(const Duration(seconds: 5));
        }
        if (mounted) {
          // 只认服务端到账确认, SDK回9000不算开通; 没确认就如实说确认中
          _payDialog(
              confirmed ? '支付宝支付成功' : '支付结果确认中',
              confirmed
                  ? 'Aimely Plus 已自动开通同步，两个人一起生效。停在本页也会实时更新天数。'
                  : '支付宝已受理，正在向服务端确认到账，请稍后回会员页刷新，不要重复付款。确认成功会自动开通，失败不会扣款也不会开通。');
        }
      } else if (mounted) {
        _payDialog(
          '支付宝支付 · ${plan.$1} ${plan.$2}',
          status == '6001'
              ? '已取消支付，没有扣款。'
              : status == '8000' || status == '6004'
                  ? '支付结果确认中，请稍后回会员页刷新，不要重复付款。'
                  : '支付宝支付没有完成，没有扣款。${result?['memo'] ?? ''}',
        );
      }
    } catch (_) {
      if (mounted) {
        _payDialog('支付宝支付 · ${plan.$1} ${plan.$2}',
            '支付宝支付暂时打不开，没有扣款。可以改用微信支付，或稍后重试。');
      }
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _joinGroupToBuyCode() async {
    final plan = _plans[_plan]!;
    await Clipboard.setData(ClipboardData(
        text: '我想购买 Aimely Plus 兑换码：${plan.$1} ${plan.$2}（${plan.$3}）'));
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(
            'mqqapi://card/show_pslcard?src_type=internal&version=1&uin=1109731425&card_type=group&source=qrcode'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      await Clipboard.setData(const ClipboardData(text: '1109731425'));
      if (mounted) {
        _payDialog(
          '进官方群购买兑换码',
          '没能拉起 QQ，官方群号 1109731425 已复制。\n\n加群后联系管理员购买 ${plan.$1}（${plan.$2}）兑换码，拿到兑换码后回到这里，在下方「兑换码开通」输入即可，两个人一起生效。',
        );
      }
    } else if (mounted) {
      toast(context, '购买信息已复制，进群后发给管理员即可');
    }
  }

  void _payDialog(String title, String body) {
    showDialog<void>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: Store.I.appBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        title: Text(title,
            style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
        content: Text(body,
            style: TextStyle(color: subInk, height: 1.55)),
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
      title: 'Aimely Plus',
      child: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          return ListView(padding: const EdgeInsets.all(16), children: [
            clayCard(color: purpleSoft, child: Row(children: [
              const StickerIcon('crown', size: 62),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.isMember ? 'Aimely Plus 生效中' : '普通用户',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: ink)),
                Text(s.memberLabel, style: TextStyle(color: subInk)),
                Text('积分 ${s.points} · 补签卡 ${s.makeupCards}',
                    style: TextStyle(color: subInk, fontSize: 12)),
                // 固定两行高度: 同步状态文案长短/换行变化时区域不跳
                SizedBox(
                  height: 30,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Text(s.assetsSyncState,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: subInk, fontSize: 11, height: 1.35)),
                  ),
                ),
                TextButton(
                  onPressed: () => Store.I.syncServerAssets(force: true),
                  child: const Text('刷新会员状态'),
                ),
              ])),
            ])),
            if (s.memberExpiringSoon || s.memberExpired) ...[
              const SizedBox(height: 14),
              clayCard(
                color: pinkSoft,
                child: Row(children: [
                  const StickerIcon('bell', size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.memberExpired
                          ? 'Aimely Plus 已到期，补签免费、积分双倍等权益已暂停。选下方套餐续费，两个人一起生效。'
                          : 'Aimely Plus 还剩 ${s.memberDaysLeft} 天到期（至 ${s.memberUntil!.month}月${s.memberUntil!.day}日），提前续费天数顺延叠加，不浪费。',
                      style: TextStyle(
                          color: pink, fontWeight: FontWeight.w800),
                    ),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('普通用户 vs Aimely Plus',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 10),
              for (final r in const [
                ('双人打卡积分', '签到+5 · 齐签+10', '双倍：签到+10 · 齐签+20'),
                ('断签补签', '补签卡或50积分', '免费补签'),
                ('定位轨迹', '今日轨迹点', '近7天轨迹回放'),
                ('定位提醒', '不可用', '到达/离开提醒（双方同意）'),
                ('App使用统计', '不可用', '应用名/次数/时长/活动时间线'),
                ('通话记录', '不可用', '备注+尾号，无备注全部号码'),
                ('远程守护', '不可用', '远程锁屏 · 实时截屏 · 录音播报'),
                ('情侣相册', '双人可见', '双人可见 · 专属贴纸相框'),
                ('一起看片', '同步播放 · 弹幕互动', '同步播放 · 弹幕互动'),
                ('专属主题', '默认奶油粉', '心动专属主题与贴纸'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    Expanded(flex: 2, child: Text(r.$1,
                        style: TextStyle(fontWeight: FontWeight.w800, color: ink))),
                    Expanded(flex: 3, child: Text(r.$2,
                        style: TextStyle(color: subInk, fontSize: 12))),
                    Expanded(flex: 3, child: Text(r.$3,
                        style: TextStyle(color: pink, fontSize: 12, fontWeight: FontWeight.w800))),
                  ]),
                ),
              Text('敏感功能还要双方都同意，任一方关闭立即失效。Aimely Plus 两个人一起生效，一人开通、双人享受。',
                  style: TextStyle(color: subInk, fontSize: 12)),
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
                          color: _plan == e.key ? Store.I.themeAccent : pinkSoft, width: 2.5),
                    ),
                    child: Column(children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(e.value.$1,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                                fontWeight: FontWeight.w900, color: ink)),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(e.value.$2,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                                fontSize: 22,
                                height: 1.3,
                                fontWeight: FontWeight.w900,
                                color: ink)),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(e.value.$3,
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: subInk, fontSize: 11, height: 1.3)),
                      ),
                    ]),
                  ),
                )),
                if (e.key != 'year') const SizedBox(width: 10),
              ],
            ]),
            const SizedBox(height: 16),
            clayCard(color: yellowSoft, child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('微信 / 支付宝支付开通',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                const SizedBox(height: 4),
                Text(
                  '选好上方套餐：微信会打开「小方块Aimely会员」小程序走微信虚拟支付，支付宝会直接拉起支付宝付款，情侣码和套餐会自动带过去。支付成功后回到 Aimely，稍等片刻会员会自动同步，两个人一起生效。两种支付都打不开时，也可以进官方 QQ 群 1109731425 购买兑换码。',
                  style: TextStyle(color: subInk, fontSize: 12, height: 1.6),
                ),
              ],
            )),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: CuteButton(
              onPressed: _paying ? null : () => _pay('微信'),
              icon: 'coin',
              child: Text('微信支付开通 · ${_plans[_plan]!.$1} ${_plans[_plan]!.$2}'),
            )),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: CuteButton(
              onPressed: _paying ? null : () => _pay('支付宝'),
              icon: 'coin',
              child: Text(_paying
                  ? '支付宝支付处理中…'
                  : '支付宝开通 · ${_plans[_plan]!.$1} ${_plans[_plan]!.$2}'),
            )),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: CuteButton(
              secondary: true,
              onPressed: _joinGroupToBuyCode,
              icon: 'group',
              child: const Text('支付打不开？进官方群购买兑换码'),
            )),
            const SizedBox(height: 14),
clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('兑换码开通',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 4),
              Text('有兑换码？输进来直接开通Aimely Plus，两个人一起生效。',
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
            clayCard(color: yellowSoft, onTap: () => push(context, const CheckinPage()),
              child: Row(children: [
                const StickerIcon('swap', size: 54),
                const SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('积分兑换 · 当前 ${s.points} 积分',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                    Text('30分换抽奖次数 · 50分换补签卡 · 520分换 Aimely Plus 30天',
                        style: TextStyle(color: subInk, fontSize: 12)),
                  ],
                )),
                const StickerIcon('chevron', size: 26, bare: true),
              ])),
            const SizedBox(height: 14),
            Text(
              'Aimely Plus 开通后两个人一起生效。进群购买兑换码后，回到本页下方输入兑换码即可开通；积分兑换和抽奖开通不受影响。\n退款说明：付了没到账、重复支付不用退钱重买，联系客服核对后直接补对应天数；想退款按剩余天数比例退（应退 = 实付 × 剩余天数 ÷ 套餐总天数），退款后剩余天数同步回收。申请请到「我的 → 联系客服」点上方「微信客服」，在微信里回复「转人工」，提供注册邮箱和订单号 / 付款截图，核对后原路退回。',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.6),
            ),
          ]);
        },
      ),
    );
  }
}

// ---------- 情侣日记 / 愿望清单 / 和好按钮 / 异地天气 / 纪念日提醒 / 双人小游戏 / 心情打卡 ----------
class DiaryPage extends StatefulWidget {
  const DiaryPage({super.key});
  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends State<DiaryPage> {
  final _ctrl = TextEditingController();
  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return SubPage(title: '情侣日记', child: ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        return ListView(padding: const EdgeInsets.all(16), children: [
          clayCard(color: pinkSoft, child: Column(children: [
            TextField(controller: _ctrl, maxLines: 3, maxLength: 500,
                decoration: cuteInput('记下今天和 Ta 的小事…')),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: CuteButton(
              onPressed: () {
                if (_ctrl.text.trim().isEmpty) return;
                s.addDiary(_ctrl.text.trim());
                _ctrl.clear();
                toast(context, '日记记好啦');
              },
              icon: 'pen', child: const Text('记一篇'),
            )),
          ])),
          const SizedBox(height: 14),
          if (s.diary.isEmpty)
            clayCard(child: Text('还没有日记，写下第一篇吧',
                style: TextStyle(fontWeight: FontWeight.w800, color: ink)))
          else
            for (final e in s.diary.reversed)
              Padding(padding: const EdgeInsets.only(bottom: 12),
                child: clayCard(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${e['author']} · ${e['day']}',
                        style: TextStyle(color: subInk, fontSize: 12)),
                    const SizedBox(height: 6),
                    Text('${e['text']}',
                        style: TextStyle(color: ink, height: 1.6)),
                  ]))),
        ]);
      },
    ));
  }
}

class WishPage extends StatefulWidget {
  const WishPage({super.key});
  @override
  State<WishPage> createState() => _WishPageState();
}

class _WishPageState extends State<WishPage> {
  final _ctrl = TextEditingController();
  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return SubPage(title: '愿望清单', child: ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        return ListView(padding: const EdgeInsets.all(16), children: [
          clayCard(color: yellowSoft, child: Row(children: [
            Expanded(child: TextField(controller: _ctrl, maxLength: 60,
                decoration: cuteInput('许个愿，比如一起去看海'))),
            const SizedBox(width: 10),
            CuteButton(onPressed: () {
              if (_ctrl.text.trim().isEmpty) return;
              s.addWish(_ctrl.text.trim());
              _ctrl.clear();
            }, child: const Text('许愿')),
          ])),
          const SizedBox(height: 14),
          if (s.wishes.isEmpty)
            clayCard(child: Text('还没有愿望，许第一个吧',
                style: TextStyle(fontWeight: FontWeight.w800, color: ink)))
          else
            for (final w in s.wishes)
              Padding(padding: const EdgeInsets.only(bottom: 10),
                child: clayCard(child: Row(children: [
                  StickerIcon(w['done'] == true ? 'check' : 'star', size: 40),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${w['text']}',
                      style: TextStyle(
                          color: w['done'] == true ? subInk : ink,
                          fontWeight: FontWeight.w800,
                          // 实现横线柔和版: 粉色波浪细线, 不用生硬黑直线
                          decoration: w['done'] == true
                              ? TextDecoration.lineThrough : null,
                          decorationColor: pink.withValues(alpha: 0.85),
                          decorationStyle: TextDecorationStyle.wavy,
                          decorationThickness: 2.2))),
                  CuteButton(secondary: true,
                      onPressed: () => s.toggleWish('${w['id']}'),
                      child: Text(w['done'] == true ? '取消' : '实现啦')),
                ]))),
        ]);
      },
    ));
  }
}

class ReconcilePage extends StatelessWidget {
  const ReconcilePage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return SubPage(title: '和好按钮', child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        clayCard(color: pinkSoft, child: Column(children: [
          const StickerIcon('hug', size: 90),
          const SizedBox(height: 12),
          Text('吵架了？先抱抱',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: ink)),
          const SizedBox(height: 8),
          Text('点一下，把「对不起，我们和好吧」发给 Ta。\n先低头的人最勇敢。',
              textAlign: TextAlign.center,
              style: TextStyle(color: subInk, height: 1.6)),
          const SizedBox(height: 18),
          SizedBox(width: double.infinity, child: CuteButton(
            onPressed: () {
              if (!s.bound) {
                toast(context, '先绑定另一半');
                push(context, const BindPage());
                return;
              }
              s.sendReconcile();
              toast(context, '和好请求发给 Ta 啦');
            },
            icon: 'hug', child: const Text('我们和好吧'),
          )),
        ])),
      ],
    ));
  }
}

class WeatherPage extends StatelessWidget {
  const WeatherPage({super.key});
  @override
  Widget build(BuildContext context) {
    return SubPage(title: '异地天气', child: ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        Widget card(String title, String weather, Color bg) => clayCard(
              color: bg,
              child: Column(children: [
                StickerIcon(title.contains('我') ? 'weather' : 'sun', size: 64),
                const SizedBox(height: 8),
                Text(title,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink)),
                const SizedBox(height: 4),
                Text(weather.isEmpty ? '暂无数据，开启定位后刷新' : weather,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: ink)),
              ]),
            );
        return ListView(padding: const EdgeInsets.all(16), children: [
          card('我这边', s.myWeather, yellowSoft),
          const SizedBox(height: 14),
          card(s.bound ? '${s.displayTa} 那边' : 'Ta 那边',
              s.bound ? s.partnerWeather : '', pinkSoft),
          const SizedBox(height: 14),
          Text('天气按各自位置查询，双方开启自动报备后同步。异地也要记得提醒 Ta 加衣服。',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.6)),
          const SizedBox(height: 12),
          CuteButton(secondary: true,
              onPressed: () async {
                await s.refreshMyStatus();
                if (context.mounted) toast(context, '已刷新');
              },
              child: const Text('刷新天气')),
        ]);
      },
    ));
  }
}

class JarPage extends StatefulWidget {
  const JarPage({super.key});
  @override
  State<JarPage> createState() => _JarPageState();
}

class _JarPageState extends State<JarPage> {
  final _amountCtrl = TextEditingController();
  @override
  void dispose() { _amountCtrl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return SubPage(title: '情侣存钱罐', child: ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        final ratio = s.jarTarget > 0 ? s.jarSaved / s.jarTarget : 0.0;
        return ListView(padding: const EdgeInsets.all(16), children: [
          clayCard(color: yellowSoft, child: Column(children: [
            const StickerIcon('jar', size: 84),
            const SizedBox(height: 10),
            Text(s.jarGoalName,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: ink)),
            const SizedBox(height: 6),
            Text('已存 ¥${s.jarSaved} / 目标 ¥${s.jarTarget}',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
            const SizedBox(height: 12),
            CuteProgressBar(value: ratio.clamp(0, 1).toDouble()),
            const SizedBox(height: 8),
            Text('完成 ${(ratio * 100).clamp(0, 100).toStringAsFixed(0)}% · 已打卡存入 ${s.jarDays.length} 天${s.jarDays.contains(s.todayKey) ? ' · 今天已存' : ''}',
                style: TextStyle(color: subInk, fontSize: 12)),
            const SizedBox(height: 8),
            Text('只记账，不碰真钱。钱还是放在你们自己的账户里，这里一起看着目标慢慢变满。',
                textAlign: TextAlign.center,
                style: TextStyle(color: subInk, fontSize: 12, height: 1.6)),
          ])),
          const SizedBox(height: 14),
          clayCard(child: Column(children: [
            Row(children: [
              Expanded(child: TextField(controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: cuteInput('今天存多少（元）'))),
              const SizedBox(width: 10),
              CuteButton(onPressed: () {
                final v = int.tryParse(_amountCtrl.text.trim()) ?? 0;
                toast(context, s.jarDeposit(v));
                if (v > 0) _amountCtrl.clear();
              }, child: const Text('存入打卡')),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              for (final v in [5, 10, 20, 52])
                Expanded(child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: CuteButton(secondary: true,
                      onPressed: () => toast(context, s.jarDeposit(v)),
                      child: Text('¥$v')),
                )),
            ]),
          ])),
          const SizedBox(height: 14),
          CuteButton(secondary: true, onPressed: () async {
            final nameCtrl = TextEditingController(text: s.jarGoalName);
            final targetCtrl = TextEditingController(text: '${s.jarTarget}');
            final ok = await showDialog<bool>(
              context: context,
              builder: (dctx) => AlertDialog(
                backgroundColor: Store.I.appBg,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
                title: Text('设置存钱目标',
                    style: TextStyle(fontWeight: FontWeight.w900, color: ink)),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: nameCtrl, maxLength: 20,
                      decoration: cuteInput('目标，比如一起去旅行')),
                  const SizedBox(height: 10),
                  TextField(controller: targetCtrl,
                      keyboardType: TextInputType.number,
                      decoration: cuteInput('目标金额（元）')),
                ]),
                actions: [
                  CuteButton(secondary: true,
                      onPressed: () => Navigator.of(dctx).pop(false),
                      child: const Text('取消')),
                  CuteButton(onPressed: () => Navigator.of(dctx).pop(true),
                      child: const Text('保存')),
                ],
              ),
            );
            if (ok == true) {
              final t = int.tryParse(targetCtrl.text.trim()) ?? 0;
              if (nameCtrl.text.trim().isNotEmpty && t > 0) {
                s.setJarGoal(nameCtrl.text.trim(), t);
                if (context.mounted) toast(context, '目标设好啦');
              }
            }
          }, child: const Text('设置目标')),
        ]);
      },
    ));
  }
}

// ---------- 双人小游戏 / 心情打卡 ----------
class GamesPage extends StatefulWidget {
  const GamesPage({super.key});
  @override State<GamesPage> createState() => _GamesPageState();
}
class _GamesPageState extends State<GamesPage> {
  static const _quiz = [
    ('Ta 最喜欢的食物是？', ['火锅', '烧烤', '面条', '甜品']),
    ('周末最想一起做什么？', ['宅家看片', '出去玩', '睡懒觉', '逛吃逛吃']),
    ('Ta 心情不好时最需要？', ['抱抱', '安静陪着', '好吃的', '逗 Ta 笑']),
    ('以后想一起去哪？', ['看海', '看雪', '大城市', '回老家']),
    ('Ta 开心时最想？', ['分享给你', '吃好吃的', '出去逛', '抱抱你']),
    ('吵架后谁先低头？', ['我', 'Ta', '一起冷静', '美食和解']),
  ];
  static const _truth = ['第一次心动是什么时候？','Ta 做过最让你感动的事？','最想和 Ta 一起完成的心愿？','吵架时你最希望 Ta 怎么哄你？','用一句话形容你们的以后','最想对 Ta 说但没说出口的话？'];
  int _qi = 0; String _truthQ = _truth.first;
  final _answerCtrl = TextEditingController();
  @override void dispose() { _answerCtrl.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final q = _quiz[_qi];
    return SubPage(title: '双人小游戏', child: ListenableBuilder(listenable: Store.I, builder: (context, _) {
      final s = Store.I;
      final sameQ = s.quizMyQ == q.$1 && s.quizTaQ == q.$1;
      return ListView(padding: const EdgeInsets.all(16), children: [
        clayCard(color: blueSoft, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [StickerIcon('quiz', size: 44), SizedBox(width: 10), Text('默契问答', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink))]),
          const SizedBox(height: 4),
          Text('两个人各选一个，选完自动同步对方答案，一样就是默契满分', style: TextStyle(color: subInk, fontSize: 12)),
          const SizedBox(height: 8),
          Text(q.$1, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in q.$2) CuteButton(secondary: !(s.quizMyQ == q.$1 && s.quizMyA == o), onPressed: () {
              s.update(() { s.quizMyQ = q.$1; s.quizMyA = o; });
              s.addTimelineOnce('mquiz|${q.$1}|$o', '我回答了默契问答「${q.$1}」：$o', mine: true);
              if (s.bound) { SyncService.I.publishReliable({'type': 'quiz', 'q': q.$1, 'answer': o}); SyncService.I.publishStatus(); }
              toast(context, s.bound ? '已同步给 Ta，等 Ta 也选' : '先绑定才能同步给 Ta');
            }, child: Text(o)),
          ]),
          const SizedBox(height: 10),
          if (s.quizMyQ == q.$1) Text('我选了：${s.quizMyA}', style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
          if (s.quizTaQ == q.$1) Text('${s.displayTa} 选了：${s.quizTaA}', style: TextStyle(color: ink, fontWeight: FontWeight.w700))
          else if (s.bound) Text('Ta 还没选这题', style: TextStyle(color: subInk, fontSize: 12)),
          if (sameQ) Padding(padding: const EdgeInsets.only(top: 6),
            child: CuteTag(Text(s.quizMyA == s.quizTaA ? '默契满分，选得一样！' : '选得不一样，聊聊为什么吧'))),
          const SizedBox(height: 10),
          CuteButton(secondary: true, onPressed: () => setState(() => _qi = (_qi + 1) % _quiz.length), child: const Text('下一题')),
        ])),
        const SizedBox(height: 14),
        clayCard(color: pinkSoft, child: Column(children: [
          const StickerIcon('truth', size: 64),
          const SizedBox(height: 8),
          Text('真心话', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
          const SizedBox(height: 4),
          Text('把问题发给 Ta，Ta 在自己手机上回答，答案自动同步回来', style: TextStyle(color: subInk, fontSize: 12), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(_truthQ, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink, height: 1.5)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: CuteButton(secondary: true, onPressed: () => setState(() => _truthQ = _truth[Random().nextInt(_truth.length)]), child: const Text('换一题'))),
            const SizedBox(width: 10),
            Expanded(child: CuteButton(onPressed: () {
              if (!s.bound) { toast(context, '先绑定另一半'); return; }
              s.update(() { s.truthMyQ = _truthQ; s.truthTaA = ''; });
              s.addTimelineOnce('mtruth|$_truthQ', '我发给 Ta 真心话：$_truthQ', mine: true);
              SyncService.I.publishReliable({'type': 'truth', 'q': _truthQ}); SyncService.I.publishStatus();
              toast(context, '已发给 Ta，等 Ta 回答');
            }, child: const Text('发给 Ta'))),
          ]),
          if (s.truthTaA.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12),
            child: Text('${s.displayTa} 回答「${s.truthMyQ}」：${s.truthTaA}', style: TextStyle(color: ink, height: 1.5, fontWeight: FontWeight.w700))),
        ])),
        if (s.truthTaQ.isNotEmpty) ...[
          const SizedBox(height: 14),
          clayCard(color: yellowSoft, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s.displayTa} 问你', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
            const SizedBox(height: 8),
            Text(s.truthTaQ, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink, height: 1.5)),
            const SizedBox(height: 10),
            if (s.truthMyA.isNotEmpty) Text('我回答了：${s.truthMyA}', style: TextStyle(color: ink, fontWeight: FontWeight.w700))
            else ...[
              TextField(controller: _answerCtrl, maxLength: 120, decoration: cuteInput('写下你的真心话')),
              const SizedBox(height: 10),
              SizedBox(width: double.infinity, child: CuteButton(onPressed: () {
                final t = _answerCtrl.text.trim(); if (t.isEmpty) return;
                s.update(() => s.truthMyA = t);
                s.addTimelineOnce('mtans|${s.truthTaQ}|$t', '我回答真心话「${s.truthTaQ}」：$t', mine: true);
                if (s.bound) { SyncService.I.publishReliable({'type': 'truth_answer', 'q': s.truthTaQ, 'answer': t}); SyncService.I.publishStatus(); }
                _answerCtrl.clear();
                toast(context, '答案已同步给 Ta');
              }, child: const Text('回答 Ta'))),
            ],
          ])),
        ],
      ]);
    }));
  }
}

class MoodPage extends StatefulWidget {
  const MoodPage({super.key});
  @override State<MoodPage> createState() => _MoodPageState();
}
class _MoodPageState extends State<MoodPage> {
  final _lineCtrl = TextEditingController();
  @override void dispose() { _lineCtrl.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    return SubPage(title: '心情打卡', child: ListenableBuilder(listenable: Store.I, builder: (context, _) {
      final s = Store.I;
      final meet = DateTime.tryParse(s.meetDay);
      final meetLeft = meet == null ? null : DateTime(meet.year, meet.month, meet.day).difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)).inDays;
      final moodToday = s.myMoodDay == s.todayKey ? s.myMood : '';
      final moodColor = switch (moodToday) {
        '开心' => yellowSoft, '甜甜的' => pinkSoft, '平静' => greenSoft,
        '有点累' => purpleSoft, '想 Ta' => yellowSoft,
        '小委屈' => blueSoft, _ => greenSoft,
      };
      return ListView(padding: const EdgeInsets.all(16), children: [
        AnimatedContainer(duration: const Duration(milliseconds: 350),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(32)),
          child: clayCard(color: moodColor, child: Column(children: [
          AnimatedSwitcher(duration: const Duration(milliseconds: 380),
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: Tween<double>(begin: 0.6, end: 1).animate(
                  CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
              child: FadeTransition(opacity: anim, child: child)),
            child: StickerIcon(moodKindFor(moodToday), size: 88,
                key: ValueKey(moodKindFor(moodToday)))),
          const SizedBox(height: 8),
          Text(moodToday.isNotEmpty ? '我今天：$moodToday' : '今天心情怎么样？',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: ink)),
          if (s.partnerMood.isNotEmpty && (s.partnerMoodDay.isEmpty || s.partnerMoodDay == s.todayKey)) ...[const SizedBox(height: 6),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              StickerIcon(moodKindFor(s.partnerMood), size: 34, bare: true),
              const SizedBox(width: 6),
              Text('${s.displayTa} 今天：${s.partnerMood}', style: TextStyle(color: subInk)),
            ])],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (final m in ['开心','甜甜的','平静','有点累','想 Ta','小委屈'])
              CuteButton(secondary: s.myMood != m, icon: moodKindFor(m), onPressed: () {
                s.update(() { s.myMood = m; s.myMoodDay = s.todayKey; });
                s.addTimelineOnce('mmood|${s.todayKey}|$m', '我今天心情：$m', mine: true);
                if (s.bound) { SyncService.I.publishReliable({'type':'mood','mood':m,'moodDay':s.todayKey,'line':s.dailyLineDay==s.todayKey?s.dailyLine:'','lineDay':s.dailyLineDay==s.todayKey?s.dailyLineDay:''}); SyncService.I.publishStatus(); }
                toast(context, s.bound ? '心情已告诉 Ta' : '记好啦，绑定后能告诉 Ta');
              }, child: Text(m)),
          ]),
        ]))),
        const SizedBox(height: 14),
        clayCard(color: pinkSoft, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('今日一句话', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
          if (s.dailyLine.isNotEmpty && s.dailyLineDay == s.todayKey) ...[const SizedBox(height: 6), Text('我：${s.dailyLine}', style: TextStyle(color: ink, height: 1.5))],
          if (s.partnerDailyLine.isNotEmpty && (s.partnerLineDay.isEmpty || s.partnerLineDay == s.todayKey)) ...[const SizedBox(height: 4), Text('${s.displayTa}：${s.partnerDailyLine}', style: TextStyle(color: subInk, height: 1.5))],
          const SizedBox(height: 10),
          TextField(controller: _lineCtrl, maxLength: 60, decoration: cuteInput('写给 Ta 的一句话')),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: CuteButton(onPressed: () {
            final t = _lineCtrl.text.trim(); if (t.isEmpty) return;
            s.update(() { s.dailyLine = t; s.dailyLineDay = s.todayKey; });
            s.addTimelineOnce('mline|${s.todayKey}|$t', '我今日一句话：$t', mine: true);
            _lineCtrl.clear();
            if (s.bound) { SyncService.I.publishReliable({'type':'mood','mood':s.myMoodDay==s.todayKey?s.myMood:'','moodDay':s.myMoodDay==s.todayKey?s.myMoodDay:'','line':t,'lineDay':s.todayKey}); SyncService.I.publishStatus(); }
            toast(context, s.bound ? '已发给 Ta' : '记好啦');
          }, child: const Text('发给 Ta'))),
        ])),
        const SizedBox(height: 14),
        clayCard(color: yellowSoft, child: Column(children: [
          const StickerIcon('meet', size: 68),
          const SizedBox(height: 8),
          Text(meetLeft == null ? '下次见面是哪天？' : meetLeft > 0 ? '还有 $meetLeft 天见面' : meetLeft == 0 ? '就是今天见面！' : '见面日已过，定下一个吧',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: ink)),
          if (s.meetDay.isNotEmpty) ...[const SizedBox(height: 4), Text('见面日 ${s.meetDay}', style: TextStyle(color: subInk))],
          const SizedBox(height: 12),
          CuteButton(onPressed: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(context: context, initialDate: meet ?? now.add(const Duration(days: 7)), firstDate: now, lastDate: DateTime(now.year + 3));
            if (picked == null) return;
            s.update(() => s.meetDay = Store.dayKey(picked));
            if (s.bound) SyncService.I.publish({'type':'meet','day':s.meetDay});
            if (context.mounted) toast(context, '见面日定好啦');
          }, child: const Text('定见面日')),
        ])),
      ]);
    }));
  }
}


// ---------- 发抖音任务详情: 流量档位奖励 + 防刷审核 + 联系方式 ----------
class DouyinTaskPage extends StatelessWidget {
  const DouyinTaskPage({super.key});
  static const _tiers = [
    ('500', 'Aimely Plus 月卡 · 30天'),
    ('1,000', 'Aimely Plus 2个月 · 60天'),
    ('2,000', 'Aimely Plus 季卡 · 90天'),
    ('5,000', 'Aimely Plus 年卡 · 365天'),
    ('8,000', 'Aimely Plus 两年 · 730天'),
    ('10,000', 'Aimely Plus 三年 · 1095天'),
    ('30,000', 'Aimely Plus 永久会员'),
  ];
  Future<void> _joinGroup(BuildContext context) async {
    final ok = await launchUrl(
      Uri.parse('mqqapi://card/show_pslcard?src_type=internal&version=1&uin=1109731425&card_type=group&source=qrcode'),
      mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      await Clipboard.setData(const ClipboardData(text: '1109731425'));
      if (context.mounted) toast(context, '没拉起 QQ，群号 1109731425 已复制');
    }
  }
  @override
  Widget build(BuildContext context) {
    return SubPage(title: '发抖音晒 Aimely', child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        clayCard(color: pinkSoft, child: Column(children: [
          const StickerIcon('movie', size: 76),
          const SizedBox(height: 8),
          Text('发一条抖音，播放量换会员', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: ink)),
          const SizedBox(height: 6),
          Text('截图或录屏 Aimely 发抖音，必须 @Aimely 官方账号（抖音号 Aimely_）并关注官方账号，保留 24 小时不删除。\n播放量到哪一档，就送哪一档会员，最高永久。没 @ 或没关注，不算参加。',
              textAlign: TextAlign.center, style: TextStyle(color: subInk, height: 1.6)),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: CuteButton(
            icon: 'movie',
            onPressed: () async {
              final ok = await launchUrl(
                Uri.parse('https://v.douyin.com/i-0U9h_G66g/'),
                mode: LaunchMode.externalApplication);
              if (!ok && context.mounted) {
                await Clipboard.setData(
                    const ClipboardData(text: 'Aimely_'));
                if (context.mounted) {
                  toast(context, '没拉起抖音，官方账号 Aimely_ 已复制，去抖音搜索关注');
                }
              }
            },
            child: const Text('关注官方抖音 Aimely_'))),
        ])),
        const SizedBox(height: 14),
        clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [StickerIcon('trophy', size: 42), SizedBox(width: 8),
            Text('流量奖励档位', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink))]),
          const SizedBox(height: 10),
          for (var i = 0; i < _tiers.length; i++)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [
              StickerIcon(i == _tiers.length - 1 ? 'crown' : (i >= 3 ? 'gift' : 'coin'), size: 38, bare: true),
              const SizedBox(width: 10),
              Expanded(child: Text('播放量 ${_tiers[i].$1} 起',
                  style: TextStyle(fontWeight: FontWeight.w900, color: ink))),
              Text(_tiers[i].$2, style: TextStyle(color: pink, fontWeight: FontWeight.w800, fontSize: 13)),
            ])),
          Text('就高档发放、不叠加：同一条作品只按最高达到的档位发一次。奖励以会员兑换码发放，审核通过后客服把兑换码发给你，在 App 会员中心输入兑换码开通，两个人一起生效。',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.6)),
        ])),
        const SizedBox(height: 14),
        clayCard(color: yellowSoft, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [StickerIcon('shield', size: 42), SizedBox(width: 8),
            Text('怎么参加', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink))]),
          const SizedBox(height: 8),
          Text('1. 先关注 Aimely 官方账号，再发抖音：截图或录屏 Aimely，带上你真实的使用感受，作品里必须 @Aimely 官方账号，保留 24 小时不删除。\n'
              '2. 播放量达档后，联系客服（下方加群或发邮件），提供：作品链接、能看到 @Aimely 官方账号的作品截图、已关注官方账号的截图、你的抖音主页截图、播放量/点赞/评论/收藏数据截图。\n'
              '3. 审核通过后客服发会员兑换码，你在 App 里兑换开通。审核前取关官方账号或删掉 @ 的，不发放奖励。',
              style: TextStyle(color: ink, height: 1.7)),
        ])),
        const SizedBox(height: 14),
        clayCard(color: blueSoft, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [StickerIcon('target', size: 42), SizedBox(width: 8),
            Text('防刷审核', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink))]),
          const SizedBox(height: 8),
          Text('审核不只看播放量，还看点赞、评论、收藏占播放量的比例：真实作品一般点赞+评论+收藏合计不低于播放量的 1% 左右，评论也应是真实留言。\n'
              '播放量很高但点赞评论收藏极低、数据短时间异常突增、评论灌水、买量刷量、搬运他人作品、发了又删重发的，视为刷量，不发放奖励，已发的兑换码作废。\n'
              '没 @Aimely 官方账号、没关注官方账号、审核前取关的，一律不发放奖励。一个抖音账号同一条作品只领一次；最终以人工审核为准。',
              style: TextStyle(color: ink, height: 1.7)),
        ])),
        const SizedBox(height: 14),
        clayCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [StickerIcon('support', size: 42), SizedBox(width: 8),
            Text('联系方式', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: ink))]),
          const SizedBox(height: 6),
          Text('达档后加官方群找管理员，或发客服邮箱，把作品链接和数据截图发过来审核。',
              style: TextStyle(color: subInk, fontSize: 12, height: 1.6)),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: CuteButton(
            onPressed: () => _joinGroup(context), icon: 'group',
            child: const Text('一键加官方 QQ 群 1109731425'))),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: CuteButton(
            secondary: true, icon: 'mail',
            onPressed: () async {
              final ok = await launchUrl(
                Uri.parse('mailto:2991792152@qq.com?subject=Aimely%20%E6%8A%96%E9%9F%B3%E4%BB%BB%E5%8A%A1%E5%AE%A1%E6%A0%B8'),
                mode: LaunchMode.externalApplication);
              if (!ok && context.mounted) {
                await Clipboard.setData(const ClipboardData(text: '2991792152@qq.com'));
                if (context.mounted) toast(context, '客服邮箱已复制');
              }
            },
            child: const Text('客服邮箱 2991792152@qq.com'))),
        ])),
      ],
    ));
  }
}

class BenefitsPage extends StatelessWidget {
  const BenefitsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return SubPage(title: '专属贴纸与主题', child: ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        Widget chip(String label, bool selected, bool locked, VoidCallback onTap) =>
            SizedBox(height: 52, child: CuteButton(secondary: !selected, onPressed: () {
              if (locked) {
                toast(context, '这是 Aimely Plus 专属权益');
                push(context, const MemberPage());
                return;
              }
              onTap();
            }, child: Text(locked ? '$label 🔒' : label,
                textAlign: TextAlign.center, maxLines: 1, softWrap: false)));
        Widget chipGrid(List<Widget> children, int columns) => GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: 52,
              children: children,
            );
        return ListView(padding: const EdgeInsets.all(16), children: [
          clayCard(color: purpleSoft, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('专属主题',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 4),
              Text(s.isMember ? 'Aimely Plus 已解锁全部主题' : s.themeTrialActive ? '主题体验生效中，全部主题可用' : '奶油粉免费，其余主题 Aimely Plus 专属',
                  style: TextStyle(color: subInk, fontSize: 12)),
              const SizedBox(height: 12),
              chipGrid([
                for (final t in Store.themeNames)
                  chip(t, s.themeName == t, t != '奶油粉' && !s.canUseExclusiveTheme, () {
                    s.setTheme(t);
                    toast(context, '主题已切换为$t');
                  }),
              ], 3),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, height: 52,
                child: CuteButton(secondary: s.themeName == '奶油粉', onPressed: () {
                  s.setTheme('奶油粉');
                  toast(context, '已恢复官方主题奶油粉');
                }, child: const Text('恢复官方主题（奶油粉）'))),
            ])),
          const SizedBox(height: 14),
          clayCard(color: pinkSoft, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('专属相册贴纸相框',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 4),
              Text(s.isMember ? '选好后情侣相册照片自动带上' : s.frameTrialActive ? '相框体验生效中，选好后照片自动带上' : '贴纸相框为 Aimely Plus 专属',
                  style: TextStyle(color: subInk, fontSize: 12)),
              const SizedBox(height: 12),
              chipGrid([
                for (final f in ['无相框', '爱心贴纸', '星星贴纸', '彩虹相框'])
                  chip(f, s.albumFrame == f, f != '无相框' && !s.canUseExclusiveFrame, () {
                    s.setAlbumFrame(f);
                    toast(context, '相框已切换为$f');
                  }),
              ], 2),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, height: 52,
                child: CuteButton(secondary: true,
                    onPressed: () => push(context, const AlbumPage()),
                    child: const Text('去情侣相册看看'))),
            ])),
          const SizedBox(height: 14),
          clayCard(color: blueSoft, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('近 7 天轨迹回放',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
              const SizedBox(height: 4),
              Text(s.isMember ? '已解锁，去定位轨迹选日期回放' : '普通用户可看今天，Aimely Plus 解锁近 7 天',
                  style: TextStyle(color: subInk, fontSize: 12)),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, height: 52,
                child: CuteButton(secondary: true,
                    onPressed: () => push(context, const TrackPage()),
                    child: const Text('去定位轨迹'))),
            ])),
        ]);
      },
    ));
  }
}
