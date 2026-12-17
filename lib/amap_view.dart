import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'amap_config.dart';
import 'sticker.dart';

/// 高德真地图 (Android SDK PlatformView)。
///
/// 隐私合规: 高德 SDK 要求初始化前必须已向用户展示含高德隐私政策的说明
/// 并取得同意, 否则地图白屏。首次使用先弹同意卡, 用户点同意后才创建
/// 原生 MapView (原生侧再调 updatePrivacyShow/Agree); 不同意则显示
/// fallback 示意地图, 不初始化 SDK。
class AmapMapView extends StatefulWidget {
  final List<AmapMarker> markers;

  /// 轨迹折线点 (WGS-84), 按时间顺序。
  final List<(double, double)> polyline;

  /// 非安卓 / 未同意隐私时显示的兜底 (示意地图)。
  final Widget fallback;

  const AmapMapView({
    super.key,
    required this.markers,
    this.polyline = const [],
    required this.fallback,
  });

  @override
  State<AmapMapView> createState() => _AmapMapViewState();
}

class _AmapMapViewState extends State<AmapMapView> {
  static const _consentKey = 'amap_privacy_agreed_v1';
  bool? _agreed; // null=读取中
  bool _failed = false; // 原生地图初始化失败 -> 示意地图, 不闪退
  MethodChannel? _channel;

  bool get _supported =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      AmapConfig.hasAndroidKey;

  @override
  void initState() {
    super.initState();
    if (_supported) {
      SharedPreferences.getInstance().then((p) {
        if (mounted) setState(() => _agreed = p.getBool(_consentKey) ?? false);
      });
    }
  }

  Map<String, dynamic> get _params => {
        'markers': widget.markers.map((m) => m.toChannelMap()).toList(),
        'polyline': widget.polyline.map((p) {
          final g = wgs84ToGcj02(p.$1, p.$2);
          return {'lat': g.$1, 'lng': g.$2};
        }).toList(),
      };

  @override
  void didUpdateWidget(AmapMapView old) {
    super.didUpdateWidget(old);
    _channel?.invokeMethod('update', _params).catchError((_) => null);
  }

  Future<void> _agree() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_consentKey, true);
    if (mounted) setState(() => _agreed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported || _failed) return widget.fallback;
    if (_agreed == null) return widget.fallback;
    if (_agreed == false) {
      return Stack(
        children: [
          Positioned.fill(child: widget.fallback),
          Positioned.fill(
            child: Container(
              color: Colors.white.withValues(alpha: 0.82),
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('开启高德地图',
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: cuteInk)),
                  const SizedBox(height: 8),
                  const Text(
                    '地图由高德地图 SDK 提供。开启后高德会处理设备信息与网络信息用于加载地图；'
                    '你和 Ta 的位置仍只在双方同意定位共享后同步，不会因为开地图就上传。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cuteSub, height: 1.6, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => launchUrl(
                        Uri.parse('https://lbs.amap.com/pages/privacy/'),
                        mode: LaunchMode.externalApplication),
                    child: const Text('查看《高德地图开放平台隐私权政策》'),
                  ),
                  FilledButton(
                    onPressed: _agree,
                    style: FilledButton.styleFrom(
                        backgroundColor: cutePink,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 28, vertical: 12)),
                    child: const Text('同意并查看地图',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 4),
                  const Text('不同意也可以继续用示意地图，不影响定位同步',
                      style: TextStyle(color: cuteSub, fontSize: 12)),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return AndroidView(
      viewType: 'aimely/amap',
      creationParams: _params,
      creationParamsCodec: const StandardMessageCodec(),
      gestureRecognizers: {
        Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
      },
      onPlatformViewCreated: (id) {
        _channel = MethodChannel('aimely/amap_$id')
          ..setMethodCallHandler((call) async {
            if (call.method == 'error' && mounted) {
              setState(() => _failed = true);
            }
            return null;
          });
      },
    );
  }
}
