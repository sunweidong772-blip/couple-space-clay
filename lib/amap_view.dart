import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'amap_config.dart';
import 'sticker.dart';

/// 高德真地图 (纯 Flutter 瓦片渲染)。
///
/// 之前用高德 Android SDK PlatformView (MapView/TextureMapView),
/// 在真机打开实时定位直接闪退 (v1.5.17~v1.5.20), 原生崩溃 try/catch
/// 兜不住。改走高德瓦片服务 (webrd*.is.autonavi.com, GCJ-02) +
/// Flutter 自绘标记/轨迹: 没有原生控件, 不可能再闪退; 拖动、缩放、
/// 双人自动框选、轨迹线都保留。坐标送进来是 WGS-84, 先转 GCJ-02
/// 再投影, 和瓦片对齐不偏。
///
/// 隐私: 首次使用先弹同意卡, 同意后才加载高德瓦片; 不同意显示
/// fallback 示意地图。
class AmapMapView extends StatefulWidget {
  final List<AmapMarker> markers;

  /// 轨迹折线点 (WGS-84), 按时间顺序。
  final List<(double, double)> polyline;

  /// 未同意隐私时显示的兜底 (示意地图)。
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

  // 地图状态: 中心点 (GCJ-02) + 整数缩放级; _fitted=false 时自动框选
  double _centerLat = 39.909187;
  double _centerLng = 116.397451;
  int _zoom = 10;
  bool _userMoved = false;
  String _fitSignature = '';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _agreed = p.getBool(_consentKey) ?? false);
    });
  }

  Future<void> _agree() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_consentKey, true);
    if (mounted) setState(() => _agreed = true);
  }

  /// 全部点 (GCJ-02): 标记 + 轨迹
  List<(double, double)> get _pointsGcj {
    final pts = <(double, double)>[];
    for (final m in widget.markers) {
      pts.add(wgs84ToGcj02(m.lat, m.lng));
    }
    for (final p in widget.polyline) {
      pts.add(wgs84ToGcj02(p.$1, p.$2));
    }
    return pts;
  }

  // Web Mercator 世界像素坐标 (给定缩放级)
  static Offset _worldPx(double lat, double lng, int zoom) {
    final scale = 256.0 * (1 << zoom);
    final x = (lng + 180) / 360 * scale;
    final sinLat = math.sin(lat * math.pi / 180).clamp(-0.9999, 0.9999);
    final y = (0.5 - math.log((1 + sinLat) / (1 - sinLat)) / (4 * math.pi)) *
        scale;
    return Offset(x, y);
  }

  static (double, double) _latLngFromWorldPx(Offset px, int zoom) {
    final scale = 256.0 * (1 << zoom);
    final lng = px.dx / scale * 360 - 180;
    final n = math.pi - 2 * math.pi * px.dy / scale;
    final lat = 180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
    return (lat, lng);
  }

  /// 按点集自动框选中心与缩放 (用户手动拖过后不打扰)
  void _fit(Size size) {
    final pts = _pointsGcj;
    final sig = pts
        .map((p) =>
            '${p.$1.toStringAsFixed(4)},${p.$2.toStringAsFixed(4)}')
        .join(';');
    if (sig == _fitSignature) return;
    _fitSignature = sig;
    if (pts.isEmpty) {
      _centerLat = 39.909187;
      _centerLng = 116.397451;
      _zoom = 10;
      return;
    }
    if (pts.length == 1) {
      _centerLat = pts[0].$1;
      _centerLng = pts[0].$2;
      _zoom = 15;
      return;
    }
    var minLat = pts[0].$1, maxLat = pts[0].$1;
    var minLng = pts[0].$2, maxLng = pts[0].$2;
    for (final p in pts) {
      minLat = math.min(minLat, p.$1);
      maxLat = math.max(maxLat, p.$1);
      minLng = math.min(minLng, p.$2);
      maxLng = math.max(maxLng, p.$2);
    }
    _centerLat = (minLat + maxLat) / 2;
    _centerLng = (minLng + maxLng) / 2;
    // 找能把全部点装进视口 (留 56px 边距) 的最大缩放级
    _zoom = 16;
    for (var z = 16; z >= 3; z--) {
      final a = _worldPx(maxLat, minLng, z);
      final b = _worldPx(minLat, maxLng, z);
      if ((b.dx - a.dx).abs() <= size.width - 112 &&
          (b.dy - a.dy).abs() <= size.height - 112) {
        _zoom = z;
        break;
      }
      _zoom = z;
    }
  }

  void _zoomBy(int delta) {
    setState(() {
      _zoom = (_zoom + delta).clamp(3, 18);
      _userMoved = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_agreed == null) return widget.fallback;
    if (_agreed == false) {
      return Stack(
        children: [
          Positioned.fill(child: widget.fallback),
          Positioned.fill(
            child: Container(
              // 近不透明: 底下示意地图/状态文字不透出来与同意卡文字重叠
              color: Colors.white.withValues(alpha: 0.96),
              // 顶部留出状态胶囊的高度, 小屏/大字体时可滚动不溢出
              padding: const EdgeInsets.fromLTRB(20, 52, 20, 16),
              child: Center(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  const Text('开启高德地图',
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: cuteInk)),
                  const SizedBox(height: 8),
                  const Text(
                    '地图由高德地图提供。开启后高德会处理设备信息与网络信息用于加载地图；'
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
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (!_userMoved) _fit(size);
        final centerPx = _worldPx(_centerLat, _centerLng, _zoom);
        // 视口左上角的世界像素
        final origin = Offset(
            centerPx.dx - size.width / 2, centerPx.dy - size.height / 2);
        Offset toScreen(double lat, double lng) {
          final w = _worldPx(lat, lng, _zoom);
          return Offset(w.dx - origin.dx, w.dy - origin.dy);
        }

        final maxTile = (1 << _zoom) - 1;
        final x0 = (origin.dx / 256).floor();
        final y0 = (origin.dy / 256).floor();
        final x1 = ((origin.dx + size.width) / 256).floor();
        final y1 = ((origin.dy + size.height) / 256).floor();

        return GestureDetector(
          onPanUpdate: (d) {
            setState(() {
              _userMoved = true;
              final c = _worldPx(_centerLat, _centerLng, _zoom) - d.delta;
              final ll = _latLngFromWorldPx(c, _zoom);
              _centerLat = ll.$1.clamp(-85, 85);
              _centerLng = ll.$2;
            });
          },
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              const Positioned.fill(
                  child: ColoredBox(color: Color(0xFFE8F0E4))),
              // 瓦片层
              for (var tx = x0; tx <= x1; tx++)
                for (var ty = y0; ty <= y1; ty++)
                  if (ty >= 0 && ty <= maxTile)
                    Positioned(
                      left: tx * 256.0 - origin.dx,
                      top: ty * 256.0 - origin.dy,
                      width: 256,
                      height: 256,
                      child: Image.network(
                        'https://webrd0${(tx + ty) % 4 + 1}.is.autonavi.com'
                        '/appmaptile?lang=zh_cn&size=1&scale=1&style=8'
                        '&x=${tx & maxTile}&y=$ty&z=$_zoom',
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) =>
                            const ColoredBox(color: Color(0xFFE8F0E4)),
                      ),
                    ),
              // 轨迹线
              if (widget.polyline.length >= 2)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _PolylinePainter([
                      for (final p in widget.polyline)
                        () {
                          final g = wgs84ToGcj02(p.$1, p.$2);
                          return toScreen(g.$1, g.$2);
                        }(),
                    ]),
                  ),
                ),
              // 标记
              for (final m in widget.markers)
                () {
                  final g = wgs84ToGcj02(m.lat, m.lng);
                  final s = toScreen(g.$1, g.$2);
                  final color = m.hue < 250
                      ? const Color(0xFF4A90D9)
                      : const Color(0xFFFF6B9D);
                  return Positioned(
                    left: s.dx - 60,
                    top: s.dy - 58,
                    width: 120,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: color, width: 1.5),
                          ),
                          child: Text(m.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: color)),
                        ),
                        Icon(Icons.location_on, color: color, size: 34),
                      ],
                    ),
                  );
                }(),
              // 缩放 + 回正
              Positioned(
                right: 10,
                bottom: 34,
                child: Column(
                  children: [
                    _mapBtn(Icons.add, () => _zoomBy(1)),
                    const SizedBox(height: 6),
                    _mapBtn(Icons.remove, () => _zoomBy(-1)),
                    const SizedBox(height: 6),
                    _mapBtn(Icons.my_location, () {
                      setState(() {
                        _userMoved = false;
                        _fitSignature = '';
                      });
                    }),
                  ],
                ),
              ),
              const Positioned(
                left: 8,
                bottom: 6,
                child: Text('高德地图',
                    style: TextStyle(fontSize: 10, color: Color(0xFF8A8A8A))),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _mapBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
            width: 38, height: 38, child: Icon(icon, size: 20, color: cuteInk)),
      ),
    );
  }
}

class _PolylinePainter extends CustomPainter {
  final List<Offset> points;
  const _PolylinePainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..strokeWidth = 8
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFFFF8FAB)
          ..strokeWidth = 5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(covariant _PolylinePainter old) => old.points != points;
}
