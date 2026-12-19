// 手绘贴纸风全局 UI: 粗描边+实心填色+小脸腮红的贴纸图标,
// 奶油粉渐变底+云朵色块, 大圆角白描边卡片, 粉色药丸标签, 胶囊导航。
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';

// 全局主题调色板: Store 切换主题时写入, 全 App 组件读这里 (不再写死粉色)
// 辅助色(黄/紫/绿/蓝)按主题色相整体旋转: 换主题时卡片/贴纸/气泡
// 一起换色系, 不再只有按钮变色、满屏还是粉黄紫绿旧配色。
class AimelyPalette {
  // 官方奶油粉原始色值(dd4939c 全局调色板改造前的定版):
  // 底 FFF3F6->FFF9F1(奶油白)->FFF6FB, 白卡, 粉点缀, 黄紫绿蓝辅助色齐全。
  // 改造后 accentSoft 铺满背景底部、白卡向粉色 lerp 45%、辅助色 variant
  // 全压到主题色相附近, 官方主题整页变粉雾 —— 这里恢复原始值。
  static bool official = true;
  static String decor = ''; // 当前主题题材装饰 kind(官方主题为空)
  static Color accent = const Color(0xFFFF7D9C);
  static Color accentLight = const Color(0xFFFF8FAB);
  static Color accentSoft = const Color(0xFFFFE3EC);
  static Color bg = const Color(0xFFFFF6F8);
  static Color ink = const Color(0xFF5B4350);
  static Color sub = const Color(0xFFB08D9C);
  static double _hueDelta = 0; // 相对默认奶油粉(色相约343°)的旋转角
  static void apply({required Color accent, required Color bg, bool official = false, String decor = ''}) {
    AimelyPalette.official = official;
    AimelyPalette.decor = official ? '' : decor;
    AimelyPalette.bg = bg;
    if (official) {
      AimelyPalette.accent = const Color(0xFFFF7D9C);
      accentLight = const Color(0xFFFF8FAB);
      accentSoft = const Color(0xFFFFE3EC);
      ink = const Color(0xFF5B4350);
      sub = const Color(0xFFB08D9C);
      _hueDelta = 0;
      return;
    }
    AimelyPalette.accent = accent;
    // 手绘贴纸风: 主色低饱和, 文字描边统一柔和可可棕
    accentLight = Color.lerp(accent, Colors.white, 0.28)!;
    accentSoft = Color.lerp(accent, Colors.white, 0.84)!;
    ink = Color.lerp(const Color(0xFF6B4A3A), accent, 0.16)!;
    sub = Color.lerp(const Color(0xFFB08A72), accent, 0.24)!;
    _hueDelta = HSLColor.fromColor(accent).hue - 343;
  }
  /// 辅助色固定官方彩色粉彩, 换主题不改(东东定版: 图标跟官方主题一样)。
  /// 主题只换背景/卡片底色/按钮/导航选中态/装饰/吉祥物。
  static Color rotate(Color base) => base;
  static Color get deep => Color.lerp(accent, const Color(0xFF2A1A22), 0.38)!;
}
const cuteCream = Color(0xFFFFF9F0); // 奶油白
const cuteCreamDeep = Color(0xFFF7E8D3); // 淡奶黄
const cuteCocoa = Color(0xFF8A6A56); // 柔和可可棕描边
Color get cuteInk => AimelyPalette.ink;
Color get cuteSub => AimelyPalette.sub;
Color get cutePink => AimelyPalette.accent;
Color get cutePink2 => AimelyPalette.accentLight;
Color get cutePinkSoft => AimelyPalette.accentSoft;
Color get cuteYellow => AimelyPalette.rotate(const Color(0xFFFFCF6B));
Color get cuteYellowSoft => AimelyPalette.rotate(const Color(0xFFFFF3D6));
Color get cuteYellowDeep => AimelyPalette.rotate(const Color(0xFFF0A13C));
Color get cutePurple => AimelyPalette.rotate(const Color(0xFFB8A7F5));
Color get cutePurpleSoft => AimelyPalette.rotate(const Color(0xFFECE6FF));
Color get cutePurpleDeep => AimelyPalette.rotate(const Color(0xFF8B7BD8));
Color get cuteGreen => AimelyPalette.rotate(const Color(0xFF6FD68F));
Color get cuteGreenSoft => AimelyPalette.rotate(const Color(0xFFE2F7E8));
Color get cuteGreenDeep => AimelyPalette.rotate(const Color(0xFF3FA97C));
Color get cuteBlue => AimelyPalette.rotate(const Color(0xFF7CC7FF));
Color get cuteBlueSoft => AimelyPalette.rotate(const Color(0xFFE1EFFF));
Color get cuteBlueDeep => AimelyPalette.rotate(const Color(0xFF4A90D9));

/// 效果图裁切的彩铅插画图标(assets/icons/), 首页/导航/状态格共用
class IllustIcon extends StatelessWidget {
  const IllustIcon(this.name, {super.key, this.size = 48});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) => Image.asset('assets/icons/$name.png',
      width: size, height: size, fit: BoxFit.contain,
      filterQuality: FilterQuality.medium);
}

/// 纸纹质感: 确定性伪随机细点+短笔触, 铺满背景模拟彩铅纸面
class PaperTexturePainter extends CustomPainter {
  const PaperTexturePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final rnd = Random(42);
    final dot = Paint()..color = cuteCocoa.withValues(alpha: 0.05);
    final light = Paint()..color = Colors.white.withValues(alpha: 0.35);
    for (var i = 0; i < 900; i++) {
      final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      canvas.drawCircle(o, rnd.nextDouble() * 1.3 + 0.4, i.isEven ? dot : light);
    }
    final stroke = Paint()
      ..color = cuteCocoa.withValues(alpha: 0.045)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 260; i++) {
      final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      final a = rnd.nextDouble() * 0.9 - 0.45;
      canvas.drawLine(o, o + Offset(7 * cos(a), 7 * sin(a)), stroke);
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// 奶油裱花波浪边: 一排圆润奶油滴落的波浪带(卡片顶边/背景上下沿/主题卡共用)
class CreamWavePainter extends CustomPainter {
  const CreamWavePainter({this.color = Colors.white, this.flip = false});
  final Color color;
  final bool flip;
  @override
  void paint(Canvas canvas, Size size) {
    if (flip) {
      canvas.translate(0, size.height);
      canvas.scale(1, -1);
    }
    const depths = [0.55, 0.95, 0.5, 0.8, 0.62, 1.0, 0.52, 0.85];
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height * 0.32);
    const seg = 30.0;
    var i = 0;
    for (var x = size.width; x > 0; x -= seg, i++) {
      final nx = (x - seg).clamp(0.0, size.width);
      path.quadraticBezierTo((x + nx) / 2,
          size.height * depths[i % depths.length], nx, size.height * 0.32);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant CreamWavePainter old) =>
      old.color != color || old.flip != flip;
}

/// 每套主题的题材装饰(手绘彩铅感: 半透明叠色 + 可可棕双线描边模拟铅笔复线)。
/// kind 由 Store.themeDecors 给出; 云朵小狗 cream=轻奶油, 其余各按题材。
class ThemeDecorPainter extends CustomPainter {
  const ThemeDecorPainter(this.kind, {this.strip = false});
  final String kind;
  final bool strip; // true=卡片/主题卡顶部一排小点缀; false=背景稀疏纹样

  Color get _a => AimelyPalette.accent;
  Color get _al => AimelyPalette.accentLight;
  Paint _fill(Color c, [double alpha = 0.62]) =>
      Paint()..color = c.withValues(alpha: alpha * 0.52);
  Paint get _pencil => Paint()
    ..color = cuteCocoa.withValues(alpha: 0.16)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _shape(Canvas c, Path p, Color col, [double alpha = 0.62]) {
    c.drawPath(p, _fill(col, alpha));
    c.drawPath(p, _pencil);
    c.save();
    c.translate(0.8, 0.6); // 彩铅复线: 描边错位再描一遍
    c.drawPath(p, _pencil..color = cuteCocoa.withValues(alpha: 0.08));
    c.restore();
  }

  void _circle(Canvas c, Offset o, double r, Color col, [double alpha = 0.62]) {
    final p = Path()..addOval(Rect.fromCircle(center: o, radius: r));
    _shape(c, p, col, alpha);
  }

  void _leaf(Canvas c, Offset o, double s, double angle, Color col) {
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(angle);
    final p = Path()
      ..moveTo(-s, 0)
      ..quadraticBezierTo(0, -s * 0.72, s, 0)
      ..quadraticBezierTo(0, s * 0.72, -s, 0)
      ..close();
    _shape(c, p, col, 0.55);
    c.drawLine(Offset(-s * 0.8, 0), Offset(s * 0.8, 0), _pencil);
    c.restore();
  }

  void _drop(Canvas c, Offset o, double s, Color col) {
    final p = Path()
      ..moveTo(o.dx, o.dy - s)
      ..cubicTo(o.dx + s * 0.85, o.dy - s * 0.1, o.dx + s * 0.7,
          o.dy + s * 0.85, o.dx, o.dy + s * 0.85)
      ..cubicTo(o.dx - s * 0.7, o.dy + s * 0.85, o.dx - s * 0.85,
          o.dy - s * 0.1, o.dx, o.dy - s)
      ..close();
    _shape(c, p, col, 0.7);
    c.drawCircle(o + Offset(-s * 0.28, s * 0.25), s * 0.16,
        _fill(Colors.white, 0.75));
  }

  void _bubble(Canvas c, Offset o, double s, Color col) {
    c.drawCircle(o, s, _fill(col, 0.20));
    c.drawCircle(o, s, _pencil..color = col.withValues(alpha: 0.55));
    c.drawArc(Rect.fromCircle(center: o, radius: s * 0.62), -2.4, 1.5, false,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round);
  }

  void _star(Canvas c, Offset o, double s, Color col) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? s : s * 0.45;
      final a = -pi / 2 + i * pi / 5;
      final pt = o + Offset(r * cos(a), r * sin(a));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    p.close();
    _shape(c, p, col, 0.72);
  }

  void _petal(Canvas c, Offset o, double s, double angle, Color col) {
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(angle);
    final p = Path()
      ..moveTo(0, -s)
      ..quadraticBezierTo(s * 0.8, -s * 0.2, 0, s)
      ..quadraticBezierTo(-s * 0.8, -s * 0.2, 0, -s)
      ..close();
    _shape(c, p, col, 0.6);
    c.restore();
  }

  void _cloudPuff(Canvas c, Offset o, double s, Color col) {
    _circle(c, o + Offset(-s * 0.55, s * 0.18), s * 0.55, col, 0.5);
    _circle(c, o + Offset(0, -s * 0.22), s * 0.72, col, 0.5);
    _circle(c, o + Offset(s * 0.58, s * 0.18), s * 0.52, col, 0.5);
  }

  /// 在 o 处画一个本套题材小元素(variant 0/1 两种元素交替)
  void _motif(Canvas c, Offset o, double s, int variant) {
    switch (kind) {
      case 'cream': // 云朵小狗: 轻奶油云朵奶盖
        _cloudPuff(c, o, s, Colors.white);
        break;
      case 'honey': // 蜂蜜滴落琥珀
        variant == 0
            ? _drop(c, o, s, const Color(0xFFE8A83E))
            : _circle(c, o, s * 0.62, const Color(0xFFF2C063), 0.7);
        break;
      case 'strawberry': // 草莓果酱
        if (variant == 0) {
          final p = Path()
            ..moveTo(o.dx, o.dy + s)
            ..cubicTo(o.dx - s * 1.05, o.dy + s * 0.1, o.dx - s * 0.55,
                o.dy - s * 0.85, o.dx, o.dy - s * 0.55)
            ..cubicTo(o.dx + s * 0.55, o.dy - s * 0.85, o.dx + s * 1.05,
                o.dy + s * 0.1, o.dx, o.dy + s)
            ..close();
          _shape(c, p, const Color(0xFFE86A7E), 0.72);
          _leaf(c, o + Offset(0, -s * 0.72), s * 0.55, 0.2,
              const Color(0xFF7BAE6A));
        } else {
          _drop(c, o, s * 0.85, const Color(0xFFE86A7E));
        }
        break;
      case 'lemon': // 柠檬汽水气泡
        variant == 0
            ? _bubble(c, o, s * 0.85, const Color(0xFFD9AC45))
            : _circle(c, o, s * 0.7, const Color(0xFFF2D06B), 0.65);
        break;
      case 'peach': // 蜜桃果冻
        if (variant == 0) {
          _circle(c, o, s * 0.85, const Color(0xFFF5B8C4), 0.62);
          c.drawArc(Rect.fromCircle(center: o, radius: s * 0.85), -1.2, 2.0,
              false, _pencil);
          _leaf(c, o + Offset(s * 0.3, -s * 0.9), s * 0.5, -0.5,
              const Color(0xFF8AB87A));
        } else {
          _bubble(c, o, s * 0.7, const Color(0xFFF09CA9));
        }
        break;
      case 'matcha': // 抹茶茶室荷叶
        variant == 0
            ? _leaf(c, o, s * 1.05, 0.35, const Color(0xFF7BAE6A))
            : _circle(c, o, s * 0.55, const Color(0xFFF5B8C4), 0.7);
        break;
      case 'grape': // 葡萄藤果园
        if (variant == 0) {
          for (final d in const [Offset(-0.45, -0.35), Offset(0.45, -0.35),
              Offset(0, 0.15), Offset(-0.4, 0.55), Offset(0.4, 0.55),
              Offset(0, 0.95)]) {
            _circle(c, o + d * s, s * 0.42, const Color(0xFF9B86C9), 0.66);
          }
          _leaf(c, o + Offset(s * 0.35, -s * 0.95), s * 0.6, -0.4,
              const Color(0xFF7BAE6A));
        } else {
          _leaf(c, o, s * 0.95, 0.7, const Color(0xFF8AB87A));
        }
        break;
      case 'snow': // 冰雪雪糕
        if (variant == 0) {
          for (var i = 0; i < 6; i++) {
            final a = i * pi / 3;
            c.drawLine(o, o + Offset(s * cos(a), s * sin(a)),
                _pencil..color = const Color(0xFF74A9C9).withValues(alpha: 0.65)
                  ..strokeWidth = 2);
          }
          _circle(c, o, s * 0.24, Colors.white, 0.85);
        } else {
          _circle(c, o, s * 0.62, Colors.white, 0.8);
        }
        break;
      case 'orange': // 橘子果园阳光
        if (variant == 0) {
          _circle(c, o, s * 0.85, const Color(0xFFF09A55), 0.68);
          _leaf(c, o + Offset(s * 0.3, -s * 0.9), s * 0.52, -0.5,
              const Color(0xFF7BAE6A));
        } else {
          _circle(c, o, s * 0.55, const Color(0xFFF2C063), 0.75);
          for (var i = 0; i < 8; i++) {
            final a = i * pi / 4;
            c.drawLine(o + Offset(s * 0.72 * cos(a), s * 0.72 * sin(a)),
                o + Offset(s * 1.0 * cos(a), s * 1.0 * sin(a)),
                _pencil..color = const Color(0xFFE59A55).withValues(alpha: 0.6)
                  ..strokeWidth = 2.2);
          }
        }
        break;
      case 'bamboo': // 竹林竹叶
        _leaf(c, o, s * 1.15, variant == 0 ? 0.65 : -0.45,
            const Color(0xFF7D9B6A));
        break;
      case 'sakura': // 樱花飘落
        _petal(c, o, s * 0.9, variant == 0 ? 0.6 : -0.8,
            const Color(0xFFF5B8D0));
        break;
      case 'cheese': // 奶酪烘焙房
        if (variant == 0) {
          final p = Path()
            ..moveTo(o.dx - s, o.dy + s * 0.65)
            ..lineTo(o.dx + s, o.dy + s * 0.65)
            ..lineTo(o.dx + s * 0.25, o.dy - s * 0.8)
            ..close();
          _shape(c, p, const Color(0xFFF2C063), 0.75);
          _circle(c, o + Offset(-s * 0.25, s * 0.3), s * 0.2,
              const Color(0xFFE0B363), 0.8);
          _circle(c, o + Offset(s * 0.45, s * 0.35), s * 0.15,
              const Color(0xFFE0B363), 0.8);
        } else {
          _star(c, o, s * 0.7, const Color(0xFFF2C063));
        }
        break;
      case 'starwhale': // 浅色星空海洋
        if (variant == 0) {
          _star(c, o, s * 0.85, const Color(0xFFF2D06B));
        } else {
          c.drawArc(Rect.fromCircle(center: o, radius: s * 0.9), 0.15, 2.2,
              false,
              _pencil..color = const Color(0xFF819EC9).withValues(alpha: 0.6)
                ..strokeWidth = 2.4);
          c.drawArc(Rect.fromCircle(center: o + Offset(0, s * 0.55),
              radius: s * 0.7), 0.15, 2.2, false,
              _pencil..color = const Color(0xFFA9C4DE).withValues(alpha: 0.55)
                ..strokeWidth = 2.2);
        }
        break;
      case 'maple': // 秋日枫叶
        if (variant == 0) {
          final p = Path();
          const pts = [Offset(0, -1), Offset(0.28, -0.45), Offset(0.85, -0.6),
            Offset(0.5, -0.05), Offset(0.95, 0.25), Offset(0.38, 0.4),
            Offset(0.45, 0.95), Offset(0.1, 0.62), Offset(-0.1, 0.62),
            Offset(-0.45, 0.95), Offset(-0.38, 0.4), Offset(-0.95, 0.25),
            Offset(-0.5, -0.05), Offset(-0.85, -0.6), Offset(-0.28, -0.45)];
          for (var i = 0; i < pts.length; i++) {
            final pt = o + pts[i] * s;
            i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
          }
          p.close();
          _shape(c, p, const Color(0xFFD98C5F), 0.68);
        } else {
          _leaf(c, o, s * 0.95, 0.9, const Color(0xFFE0B363));
        }
        break;
      case 'milktea': // 奶茶店珍珠
        if (variant == 0) {
          _circle(c, o, s * 0.62, const Color(0xFF8A6A56), 0.78);
          c.drawCircle(o + Offset(-s * 0.22, -s * 0.22), s * 0.16,
              _fill(Colors.white, 0.8));
        } else {
          _bubble(c, o, s * 0.72, const Color(0xFFCBA887));
        }
        break;
      case 'cotton': // 棉花糖云朵
        _cloudPuff(c, o, s, variant == 0
            ? const Color(0xFFF5C8DE) : const Color(0xFFD8C8F0));
        break;
      case 'blueberry': // 蓝莓果酱
        if (variant == 0) {
          _circle(c, o, s * 0.8, const Color(0xFF8E95C9), 0.7);
          _star(c, o + Offset(0, -s * 0.35), s * 0.3,
              const Color(0xFF6E76B8));
        } else {
          _drop(c, o, s * 0.85, const Color(0xFF8E95C9));
        }
        break;
      case 'mango': // 芒果冰沙
        variant == 0
            ? _circle(c, o, s * 0.82, const Color(0xFFF2B84B), 0.68)
            : _bubble(c, o, s * 0.72, const Color(0xFFECB356));
        break;
      case 'seal': // 冰淇淋气泡
        if (variant == 0) {
          _circle(c, o + Offset(0, -s * 0.3), s * 0.72,
              const Color(0xFFF5C8DE), 0.72);
          final cone = Path()
            ..moveTo(o.dx - s * 0.55, o.dy + s * 0.15)
            ..lineTo(o.dx + s * 0.55, o.dy + s * 0.15)
            ..lineTo(o.dx, o.dy + s * 1.05)
            ..close();
          _shape(c, cone, const Color(0xFFE0B887), 0.72);
        } else {
          _bubble(c, o, s * 0.75, const Color(0xFF8FC2BA));
        }
        break;
      case 'mint': // 薄荷云纹
        if (variant == 0) {
          c.drawArc(Rect.fromCircle(center: o, radius: s * 0.85), 0.3, 4.6,
              false,
              _pencil..color = const Color(0xFF72B9A2).withValues(alpha: 0.6)
                ..strokeWidth = 2.4);
          c.drawArc(Rect.fromCircle(center: o, radius: s * 0.45), 0.3, 4.6,
              false,
              _pencil..color = const Color(0xFF9AD0BE).withValues(alpha: 0.55)
                ..strokeWidth = 2.2);
        } else {
          _leaf(c, o, s * 0.85, 0.5, const Color(0xFF72B9A2));
        }
        break;
      default:
        _star(c, o, s * 0.8, _al);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (kind.isEmpty) return;
    if (strip) {
      // 卡片顶部一排稀疏小点缀, 不整圈围边
      final n = (size.width / 120).floor().clamp(2, 5);
      for (var i = 0; i < n; i++) {
        final x = size.width * (i + 0.5) / n;
        _motif(canvas, Offset(x, size.height * 0.55), 5.0, i % 2);
      }
      return;
    }
    // 背景稀疏纹样: 只在四周边缘, 不挡内容
    final spots = <(double, double, double)>[
      (0.07, 0.09, 8), (0.93, 0.14, 7), (0.05, 0.45, 6),
      (0.95, 0.52, 8), (0.08, 0.78, 7), (0.92, 0.84, 7),
    ];
    for (var i = 0; i < spots.length; i++) {
      final (fx, fy, s) = spots[i];
      _motif(canvas, Offset(size.width * fx, size.height * fy), s, i % 2);
    }
    // 草莓小兔额外: 左下角一小块格纹野餐布
    if (kind == 'strawberry') {
      final cell = 13.0;
      for (var r = 0; r < 3; r++) {
        for (var col = 0; col < 4; col++) {
          if ((r + col).isEven) continue;
          canvas.drawRect(
              Rect.fromLTWH(6 + col * cell, size.height - 52 + r * cell,
                  cell, cell),
              _fill(const Color(0xFFE86A7E), 0.20));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant ThemeDecorPainter old) =>
      old.kind != kind || old.strip != strip;
}

/// 全局背景: 奶油粉渐变 + 柔光色块 + 云朵 + 小爱心
class CuteBackground extends StatelessWidget {
  const CuteBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: AimelyPalette.official
                ? const [
                    Color(0xFFFFF3F6),
                    Color(0xFFFFF9F1),
                    Color(0xFFFFF6FB),
                  ]
                : AimelyPalette.decor == 'cream'
                    ? [AimelyPalette.bg, cuteCream,
                        Color.lerp(AimelyPalette.accentSoft, cuteCreamDeep, 0.45)!]
                    : [AimelyPalette.bg,
                        Color.lerp(AimelyPalette.bg, Colors.white, 0.45)!,
                        Color.lerp(AimelyPalette.accentSoft, Colors.white, 0.35)!],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: CustomPaint(painter: PaperTexturePainter())),
            const Positioned.fill(child: CustomPaint(painter: _DecoPainter())),
            if (!AimelyPalette.official)
              Positioned.fill(
                  child: CustomPaint(
                      painter: ThemeDecorPainter(AimelyPalette.decor))),
            child,
          ],
        ),
      );
}

class _DecoPainter extends CustomPainter {
  const _DecoPainter();
  @override
  void paint(Canvas canvas, Size size) {
    void blob(Offset c, double r, Color col) =>
        canvas.drawCircle(c, r, Paint()..color = col.withValues(alpha: 0.5));
    blob(Offset(size.width - 10, -30), 110, AimelyPalette.rotate(const Color(0xFFFFD9E6)));
    blob(Offset(-50, size.height * 0.38), 85, AimelyPalette.rotate(const Color(0xFFFFECC9)));
    blob(Offset(size.width + 20, size.height * 0.85), 75, AimelyPalette.rotate(const Color(0xFFE4DCFF)));
    void cloud(Offset c, double s, double a) {
      final p = Paint()..color = Colors.white.withValues(alpha: a);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: 86 * s, height: 26 * s),
              Radius.circular(20 * s)),
          p);
      canvas.drawCircle(c + Offset(-18 * s, -12 * s), 19 * s, p);
      canvas.drawCircle(c + Offset(12 * s, -9 * s), 14 * s, p);
    }

    cloud(Offset(size.width - 70, 74), 1, 0.85);
    cloud(Offset(48, size.height * 0.52), 0.75, 0.5);
    if (AimelyPalette.decor == 'cream') {
      // 只有云朵小狗: 云朵奶盖旋纹
      final swirl = Paint()
        ..color = cuteCocoa.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
          Rect.fromCircle(
              center: Offset(size.width - 82, 66), radius: 13),
          0.4, 4.2, false, swirl);
      canvas.drawArc(
          Rect.fromCircle(center: Offset(40, size.height * 0.52 - 5), radius: 9),
          0.4, 4.2, false, swirl);
    }
    // 小爱心点缀
    void heart(Offset c, double s, Color col) {
      final path = Path()
        ..moveTo(c.dx, c.dy + 8 * s)
        ..cubicTo(c.dx - 14 * s, c.dy - 2 * s, c.dx - 8 * s, c.dy - 12 * s,
            c.dx, c.dy - 5 * s)
        ..cubicTo(c.dx + 8 * s, c.dy - 12 * s, c.dx + 14 * s, c.dy - 2 * s,
            c.dx, c.dy + 8 * s);
      canvas.drawPath(path, Paint()..color = col.withValues(alpha: 0.55));
    }

    heart(Offset(size.width - 34, 150), 0.8, AimelyPalette.accentLight);
    heart(Offset(26, 210), 0.6, cuteYellow);
    heart(Offset(size.width - 26, size.height * 0.62), 0.65, cutePurple);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

/// 大圆角卡片: 白底/柔色渐变 + 白描边 + 粉色柔影
class CuteCard extends StatelessWidget {
  const CuteCard({super.key, required this.child, this.color, this.onTap, this.padding});
  final Widget child;
  final Color? color;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  @override
  Widget build(BuildContext context) {
    // 官方主题: 白卡就是白卡、彩卡原色(原始定版), 保持原样不动
    if (AimelyPalette.official) {
      final base = color ?? Colors.white;
      final w = Container(
        padding: padding ?? const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [base.withValues(alpha: 0.96), Color.lerp(base, Colors.white, 0.45)!],
          ),
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: cuteCocoa.withValues(alpha: 0.38), width: 1.6),
          boxShadow: [
            BoxShadow(
                color: cutePink.withValues(alpha: 0.16),
                blurRadius: 30,
                offset: const Offset(0, 13)),
          ],
        ),
        child: child,
      );
      if (onTap == null) return w;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(32),
          child: w,
        ),
      );
    }
    // 吉祥物主题手绘风: 卡片轻染主色, 顶部一排本套题材小点缀(云朵小狗为细奶盖),
    // 柔和细描边; 不做整圈厚边框
    final isCream = AimelyPalette.decor == 'cream';
    final base = Color.lerp(
        Color.lerp(color ?? Colors.white, cuteCream, isCream ? 0.38 : 0.12)!,
        AimelyPalette.accentSoft, 0.14)!;
    final w = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base.withValues(alpha: 0.97),
            Color.lerp(base, isCream ? cuteCream : Colors.white, 0.5)!],
        ),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: cuteCocoa.withValues(alpha: 0.38), width: 1.6),
        boxShadow: [
          BoxShadow(
              color: cutePink.withValues(alpha: 0.18),
              blurRadius: 30,
              offset: const Offset(0, 13)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Stack(children: [
          if (isCream)
            Positioned(
              top: 0, left: 0, right: 0, height: 9,
              child: CustomPaint(
                  painter: CreamWavePainter(
                      color: Colors.white.withValues(alpha: 0.55))),
            )
          else
            Positioned(
              top: 1, left: 10, right: 10, height: 17,
              child: CustomPaint(
                  painter: ThemeDecorPainter(AimelyPalette.decor,
                      strip: true)),
            ),
          Padding(padding: padding ?? const EdgeInsets.all(18), child: child),
        ]),
      ),
    );
    if (onTap == null) return w;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(32),
        child: w,
      ),
    );
  }
}

/// 粉色药丸标签
class CuteTag extends StatelessWidget {
  const CuteTag(this.child, {super.key, this.solid = false});
  final Widget child;
  final bool solid;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: solid ? cutePink2 : Colors.white,
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
                color: cutePink.withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 4)),
          ],
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
              color: solid ? Colors.white : cutePink,
              fontSize: 11.5,
              height: 1.3,
              fontWeight: FontWeight.w800),
          child: FittedBox(fit: BoxFit.scaleDown, child: child),
        ),
      );
}

/// 圆润渐变按钮
class CuteButton extends StatelessWidget {
  const CuteButton({super.key, required this.onPressed, required this.child, this.icon, this.secondary = false});
  final VoidCallback? onPressed;
  final Widget child;
  final Object? icon; // IconData 或 String(贴纸 kind)
  final bool secondary;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            gradient: AimelyPalette.decor == 'cream'
                // 只有云朵小狗轻奶油: 按钮带奶油光泽, 低饱和不腻
                ? (secondary
                    ? LinearGradient(colors: [
                        Colors.white,
                        cuteCream,
                        cutePinkSoft,
                      ], stops: const [0, 0.45, 1])
                    : LinearGradient(colors: [
                        Color.lerp(cutePink2, Colors.white, 0.38)!,
                        cutePink2,
                        cutePink,
                      ], stops: const [0, 0.42, 1]))
                : (secondary
                    ? LinearGradient(colors: [Colors.white, cutePinkSoft])
                    : LinearGradient(colors: [cutePink2, cutePink])),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: cuteCocoa.withValues(alpha: 0.35), width: 1.5),
            boxShadow: [
              BoxShadow(
                  color: cutePink.withValues(alpha: secondary ? 0.18 : 0.42),
                  blurRadius: 20,
                  offset: const Offset(0, 9)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon is String) ...[
                StickerIcon(icon as String, size: 26, bare: true),
                const SizedBox(width: 7),
              ] else if (icon is IconData) ...[
                Icon(icon as IconData,
                    size: 19, color: secondary ? cutePink : Colors.white),
                const SizedBox(width: 7),
              ] else if (icon is Widget) ...[
                icon as Widget,
                const SizedBox(width: 7),
              ],
              Flexible(
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                      color: secondary ? cutePink : Colors.white,
                      fontWeight: FontWeight.w900,
                      height: 1.3,
                      fontSize: 15),
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: child is Text
                          ? Text((child as Text).data ?? '',
                              maxLines: 1, softWrap: false)
                          : child),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 粉色圆润开关
class CuteSwitch extends StatelessWidget {
  const CuteSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutBack,
          width: 58,
          height: 34,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            gradient: value
                ? LinearGradient(colors: [cutePink2, cutePink])
                : LinearGradient(colors: [cutePinkSoft, Color.lerp(cutePinkSoft, Colors.white, 0.5)!]),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: cuteCocoa.withValues(alpha: 0.35), width: 1.5),
            boxShadow: [
              BoxShadow(
                  color: cutePink.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 5)),
            ],
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutBack,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(
                  color: Colors.white, shape: BoxShape.circle),
              child: Center(
                child: StickerIcon(value ? 'heart' : 'moon', size: 15, bare: true),
              ),
            ),
          ),
        ),
      );
}

class CuteProgressBar extends StatelessWidget {
  const CuteProgressBar({super.key, required this.value, this.color});
  final double value;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
        height: 12,
        decoration: BoxDecoration(
            color: cutePinkSoft,
            borderRadius: BorderRadius.circular(999)),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: value.clamp(0, 1),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [Color.lerp(color ?? cutePink, Colors.white, 0.35)!, color ?? cutePink]),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      );
}

class CuteRing extends StatelessWidget {
  const CuteRing({super.key, required this.value, required this.child, this.size = 104, this.color});
  final double value;
  final Widget child;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
                size: Size(size, size),
                painter: _RingPainter(value.clamp(0, 1), color ?? cuteGreen)),
            Container(
              width: size - 26,
              height: size - 26,
              decoration: const BoxDecoration(
                  color: Colors.white, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: child,
            ),
          ],
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.color);
  final double v;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final track = Paint()
      ..color = Color.lerp(color, Colors.white, 0.78)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13;
    canvas.drawCircle(size.center(Offset.zero), size.width / 2 - 7, track);
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(7), -pi / 2, 2 * pi * v, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.v != v || old.color != color;
}

/// 粉色渐变头像 + 在线绿点
class CuteAvatar extends StatelessWidget {
  const CuteAvatar({super.key, required this.name, this.size = 50, this.blue = false, this.imageBytes});
  final String name;
  final double size;
  final bool blue;
  final Uint8List? imageBytes; // 自定义头像(缩略图字节), 有则优先显示
  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: blue
                    ? [cuteBlue, cuteBlueDeep]
                    : [cutePinkSoft, cutePink2],
              ),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [
                BoxShadow(
                    color: cutePink.withValues(alpha: 0.4),
                    blurRadius: 16,
                    offset: const Offset(0, 7)),
              ],
            ),
            alignment: Alignment.center,
            child: imageBytes != null && imageBytes!.isNotEmpty
                ? ClipOval(
                    child: Image.memory(imageBytes!,
                        width: size, height: size, fit: BoxFit.cover))
                : Text(name.isEmpty ? '?' : name.characters.first,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: size * 0.42,
                        fontWeight: FontWeight.w900)),
          ),
          Positioned(
            right: 1,
            bottom: 2,
            child: Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                  color: const Color(0xFF5FD68B),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5)),
            ),
          ),
        ],
      );
}

/// 分组列表 (替代 ClayGroup/ListTile)
class CuteGroup extends StatelessWidget {
  const CuteGroup({super.key, required this.children, this.header});
  final List<Widget> children;
  final Widget? header;
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 8),
              child: DefaultTextStyle.merge(
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900, color: cuteInk),
                  child: header!),
            ),
          CuteCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                        height: 1, indent: 18, endIndent: 18, color: cutePinkSoft),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      );
}

class CuteListTile extends StatelessWidget {
  const CuteListTile({super.key, required this.title, this.subtitle, this.trailing, this.onTap, this.leading});
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Widget? leading;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DefaultTextStyle.merge(
                          style: TextStyle(
                              fontSize: 15.5,
                              height: 1.3,
                              fontWeight: FontWeight.w800,
                              color: cuteInk),
                          child: title),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: DefaultTextStyle.merge(
                              style: TextStyle(
                                  fontSize: 12, height: 1.35, color: cuteSub),
                              child: subtitle!),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
        ),
      );
}

InputDecoration cuteInput(String hint, {String? label, Widget? suffixIcon}) => InputDecoration(
      hintText: hint,
      labelText: label,
      suffixIcon: suffixIcon,
      hintStyle: TextStyle(color: cuteSub),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: const BorderSide(color: Colors.white, width: 2)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: const BorderSide(color: Colors.white, width: 2)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: cutePink2, width: 2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 19, vertical: 14),
    );

/// 手绘贴纸图标: 白色不规则贴纸底 + 微歪 + 粗描边实心小脸图标
class StickerIcon extends StatelessWidget {
  const StickerIcon(this.kind, {super.key, this.size = 60, this.bare = false});
  final String kind;
  final double size;
  final bool bare;
  @override
  Widget build(BuildContext context) {
    final rot = ((kind.hashCode % 5) - 2) * 0.035;
    final art = CustomPaint(
        size: Size(size * (bare ? 1 : 0.84), size * (bare ? 1 : 0.84)),
        painter: _StickerPainter(kind));
    if (bare) return Transform.rotate(angle: rot, child: art);
    return Transform.rotate(
      angle: rot,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.elliptical(58, 48),
            topRight: Radius.elliptical(42, 56),
            bottomLeft: Radius.elliptical(45, 44),
            bottomRight: Radius.elliptical(55, 52),
          ),
          boxShadow: [
            BoxShadow(
                color: cuteInk.withValues(alpha: 0.10),
                blurRadius: 0,
                offset: const Offset(0, 5)),
            BoxShadow(
                color: cutePink.withValues(alpha: 0.28),
                blurRadius: 18,
                offset: const Offset(0, 10)),
          ],
        ),
        child: art,
      ),
    );
  }
}

/// Material 图标 -> 贴纸 kind 映射 (全局替换入口)
String stickerKindFor(IconData icon) {
  final m = <IconData, String>{
    Icons.location_on_outlined: 'pin', Icons.location_on: 'pin',
    Icons.route_outlined: 'route', Icons.restaurant_outlined: 'bowl',
    Icons.favorite_border: 'sunrise', Icons.favorite: 'rings',
    Icons.phone_android_outlined: 'phone', Icons.lock_outline: 'lock',
    Icons.build_outlined: 'wand', Icons.link: 'linkPair',
    Icons.directions_walk: 'walk', Icons.battery_charging_full: 'battery',
    Icons.wifi: 'wifi', Icons.wb_sunny_outlined: 'weather',
    Icons.home_outlined: 'home', Icons.home: 'home',
    Icons.chat_bubble_outline: 'chat', Icons.chat_bubble: 'chat',
    Icons.explore_outlined: 'compass', Icons.explore: 'compass',
    Icons.person_outline: 'person', Icons.person: 'person',
    Icons.bolt_outlined: 'bolt', Icons.send: 'send',
    Icons.casino_outlined: 'dice', Icons.celebration_outlined: 'cake',
    Icons.movie_outlined: 'movie', Icons.mic_none_outlined: 'mic',
    Icons.screenshot_monitor_outlined: 'screen',
    Icons.screen_share_outlined: 'camera', Icons.emergency_outlined: 'sos',
    Icons.add: 'add', Icons.share_outlined: 'share',
    Icons.navigation_outlined: 'pin', Icons.music_note_outlined: 'music',
    Icons.signal_cellular_alt: 'signal', Icons.shopping_bag_outlined: 'bag',
    Icons.call_outlined: 'sos', Icons.lock_open_outlined: 'lock',
    Icons.play_arrow: 'play', Icons.pause: 'pause',
    Icons.replay_10: 'back', Icons.forward_10: 'fwd',
    Icons.chevron_right: 'chevron', Icons.photo_library_outlined: 'photo',
    Icons.checklist_outlined: 'target', Icons.star_outline: 'star',
    Icons.star: 'crown', Icons.star_border: 'star',
    Icons.menu_book_outlined: 'book', Icons.volunteer_activism_outlined: 'hug',
    Icons.savings_outlined: 'jar', Icons.sports_esports_outlined: 'game',
    Icons.mood_outlined: 'mood', Icons.calendar_month_outlined: 'calendar',
    Icons.cake_outlined: 'cake', Icons.mail_outline: 'mail',
    Icons.favorite_outline: 'sunrise', Icons.emoji_emotions_outlined: 'mood',
  };
  return m[icon] ?? 'heart';
}

/// 心情文案 -> 专属心情脸图标
String moodKindFor(String mood) => switch (mood) {
      '开心' => 'moodHappy',
      '甜甜的' => 'moodSweet',
      '平静' => 'moodCalm',
      '有点累' => 'moodTired',
      '想 Ta' => 'moodMiss',
      '小委屈' => 'moodSad',
      _ => 'mood',
    };

class _StickerPainter extends CustomPainter {
  _StickerPainter(this.kind);
  final String kind;

  // 图标配色固定官方彩色版, 换主题不跟着变(遮蔽顶层主题 getter)
  Color get cutePink => const Color(0xFFFF7D9C);
  Color get cutePink2 => const Color(0xFFFF8FAB);
  Color get cuteYellow => const Color(0xFFFFCF6B);
  Color get cuteYellowDeep => const Color(0xFFF0A13C);
  Color get cutePurple => const Color(0xFFB8A7F5);
  Color get cutePurpleDeep => const Color(0xFF8B7BD8);
  Color get cuteGreen => const Color(0xFF6FD68F);
  Color get cuteGreenDeep => const Color(0xFF3FA97C);
  Color get cuteBlue => const Color(0xFF7CC7FF);
  Color get cuteBlueDeep => const Color(0xFF4A90D9);

  Paint fill(Color c) => Paint()..color = c;
  Paint get line => Paint()
    ..color = cuteInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    switch (kind) {
      case 'pin': _pin(canvas); break;
      case 'route': _route(canvas); break;
      case 'bowl': _bowl(canvas); break;
      case 'heart': _heartFace(canvas, 24, 24, 17, cutePink2); break;
      case 'hearts': _hearts(canvas); break;
      case 'phone': _phone(canvas); break;
      case 'lock': _lock(canvas, cuteBlue, face: false); break;
      case 'lockYellow': _lock(canvas, cuteYellow, face: true); break;
      case 'wand': _wand(canvas); break;
      case 'walk': _walk(canvas); break;
      case 'battery': _battery(canvas); break;
      case 'wifi': _wifi(canvas); break;
      case 'sun': _sun(canvas); break;
      case 'home': _home(canvas); break;
      case 'chat': _chat(canvas); break;
      case 'compass': _compass(canvas); break;
      case 'person': _person(canvas); break;
      case 'bolt': _bolt(canvas); break;
      case 'send': _send(canvas); break;
      case 'dice': _dice(canvas); break;
      case 'cake': _cake(canvas); break;
      case 'movie': _movie(canvas); break;
      case 'mic': _mic(canvas); break;
      case 'screen': _screen(canvas); break;
      case 'camera': _camera(canvas); break;
      case 'sos': _sos(canvas); break;
      case 'add': _add(canvas); break;
      case 'share': _share(canvas); break;
      case 'music': _music(canvas); break;
      case 'signal': _signal(canvas); break;
      case 'bag': _bag(canvas); break;
      case 'play': _play(canvas); break;
      case 'pause': _pause(canvas); break;
      case 'back': _skip(canvas, true); break;
      case 'fwd': _skip(canvas, false); break;
      case 'chevron': _chevron(canvas); break;
      case 'moon': _moon(canvas); break;
      case 'star': _star(canvas, 24, 24, 15, cuteYellow); break;
      case 'check': _check(canvas); break;
      case 'book': _book(canvas); break;
      case 'hug': _hug(canvas); break;
      case 'jar': _jar(canvas); break;
      case 'game': _game(canvas); break;
      case 'mood': _mood(canvas); break;
      case 'calendar': _calendar(canvas); break;
      case 'mail': _mail(canvas); break;
      case 'moodHappy': _moodFace(canvas, 'happy'); break;
      case 'moodSweet': _moodFace(canvas, 'sweet'); break;
      case 'moodCalm': _moodFace(canvas, 'calm'); break;
      case 'moodTired': _moodFace(canvas, 'tired'); break;
      case 'moodMiss': _moodFace(canvas, 'miss'); break;
      case 'moodSad': _moodFace(canvas, 'sad'); break;
      case 'rings': _rings(canvas); break;
      case 'weather': _weather(canvas); break;
      case 'gift': _gift(canvas); break;
      case 'wheel': _wheel(canvas); break;
      case 'crown': _crown(canvas); break;
      case 'coin': _coin(canvas); break;
      case 'save': _save(canvas); break;
      case 'key': _key(canvas); break;
      case 'brokenHeart': _brokenHeart(canvas); break;
      case 'hourglass': _hourglass(canvas); break;
      case 'photo': _photo(canvas); break;
      case 'flag': _flag(canvas); break;
      case 'pen': _pen(canvas); break;
      case 'support': _support(canvas); break;
      case 'cube': _cube(canvas); break;
      case 'update': _update(canvas); break;
      case 'shield': _shield(canvas); break;
      case 'bell': _bell(canvas); break;
      case 'trophy': _trophy(canvas); break;
      case 'target': _target(canvas); break;
      case 'swap': _swap(canvas); break;
      case 'linkPair': _linkPair(canvas); break;
      case 'group': _group(canvas); break;
      case 'globe': _globe(canvas); break;
      case 'truth': _truth(canvas); break;
      case 'quiz': _quiz(canvas); break;
      case 'meet': _meet(canvas); break;
      case 'stamp': _stamp(canvas); break;
      case 'sunrise': _sunrise(canvas); break;
      case 'ticket': _ticket(canvas); break;
      case 'rainbow': _rainbow(canvas); break;
      case 'cloud': _cloud(canvas); break;
      case 'bow': _bow(canvas); break;
      case 'flower': _flower(canvas); break;
      case 'candy': _candy(canvas); break;
      case 'cherry': _cherry(canvas); break;
      default: _heartFace(canvas, 24, 24, 17, cutePink2);
    }
  }

  @override
  bool shouldRepaint(covariant _StickerPainter old) => true; // 主题切换时贴纸配色也要重绘

  // ----- 基础零件 -----
  Path heartPath(double cx, double cy, double w) {
    final h = w * 0.92;
    return Path()
      ..moveTo(cx, cy + h * 0.55)
      ..cubicTo(cx - w * 1.05, cy - h * 0.05, cx - w * 0.72, cy - h * 0.78,
          cx - w * 0.34, cy - h * 0.72)
      ..cubicTo(cx - w * 0.12, cy - h * 0.68, cx - w * 0.03, cy - h * 0.5, cx,
          cy - h * 0.38)
      ..cubicTo(cx + w * 0.03, cy - h * 0.5, cx + w * 0.12, cy - h * 0.68,
          cx + w * 0.34, cy - h * 0.72)
      ..cubicTo(cx + w * 0.72, cy - h * 0.78, cx + w * 1.05, cy - h * 0.05, cx,
          cy + h * 0.55)
      ..close();
  }

  void face(Canvas c, double cx, double cy, [double s = 1]) {
    c.drawCircle(Offset(cx - 5 * s, cy), 1.9 * s, fill(cuteInk));
    c.drawCircle(Offset(cx + 5 * s, cy), 1.9 * s, fill(cuteInk));
    final smile = Path()
      ..moveTo(cx - 3.4 * s, cy + 4.4 * s)
      ..quadraticBezierTo(cx, cy + 7.4 * s, cx + 3.4 * s, cy + 4.4 * s);
    c.drawPath(smile, line..strokeWidth = 2.4 * s);
    c.drawCircle(Offset(cx - 9.5 * s, cy + 3.6 * s), 2.7 * s,
        fill(AimelyPalette.rotate(const Color(0xFFFFB3C9))));
    c.drawCircle(Offset(cx + 9.5 * s, cy + 3.6 * s), 2.7 * s,
        fill(AimelyPalette.rotate(const Color(0xFFFFB3C9))));
  }

  void shape(Canvas c, Path p, Color col) {
    c.drawPath(p, fill(col));
    c.drawPath(p, line);
  }

  void rrect(Canvas c, Rect r, double rad, Color col) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(rad));
    c.drawRRect(rr, fill(col));
    c.drawRRect(rr, line);
  }

  void circle(Canvas c, Offset o, double r, Color col) {
    c.drawCircle(o, r, fill(col));
    c.drawCircle(o, r, line);
  }

  // ----- 各图标 -----
  void _pin(Canvas c) {
    final p = Path()
      ..moveTo(24, 43)
      ..cubicTo(15, 34, 9, 27.5, 9.5, 19.5)
      ..cubicTo(10, 12, 15, 7, 21, 7.5)
      ..cubicTo(22.4, 7.6, 23.2, 8.4, 24, 9.6)
      ..cubicTo(24.8, 8.4, 25.8, 7.6, 27.4, 7.4)
      ..cubicTo(34, 6.8, 39, 12, 38.5, 19.5)
      ..cubicTo(38, 27.5, 33, 34, 24, 43)
      ..close();
    shape(c, p, cutePink);
    shape(c, heartPath(24, 20, 8), Colors.white);
    c.drawCircle(const Offset(16.5, 14.5), 2, fill(Colors.white));
  }

  void _route(Canvas c) {
    final dash = Paint()
      ..color = cuteInk
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final pts = [const Offset(11, 37), const Offset(18, 30), const Offset(16, 23), const Offset(24, 20), const Offset(31, 15), const Offset(37, 10)];
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i], b = pts[i + 1];
      for (var t = 0.0; t < 1; t += 0.34) {
        c.drawCircle(Offset.lerp(a, b, t)!, 1.7, dash);
      }
    }
    shape(c, heartPath(12, 38, 8), AimelyPalette.rotate(const Color(0xFFFFB3C9)));
    circle(c, const Offset(38, 10), 7, cuteBlue);
    shape(c, heartPath(38, 10.5, 4), Colors.white);
  }

  void _bowl(Canvas c) {
    for (final x in [17.0, 26.0, 35.0]) {
      final steam = Path()
        ..moveTo(x, 16)
        ..cubicTo(x - 2.5, 13, x + 2.5, 11.5, x, 8);
      c.drawPath(steam, line..color = AimelyPalette.accent..strokeWidth = 3);
    }
    final bowl = Path()
      ..moveTo(8, 23)
      ..lineTo(40, 23)
      ..cubicTo(39.5, 33, 33.5, 40, 24, 40)
      ..cubicTo(14.5, 40, 8.5, 33, 8, 23)
      ..close();
    shape(c, bowl, cuteYellow);
    final rim = Path()
      ..moveTo(7, 23)
      ..cubicTo(12, 20, 17, 25, 22, 22)
      ..cubicTo(27, 19, 32, 25, 41, 22)
      ..cubicTo(42, 25, 39, 27, 35, 27)
      ..lineTo(13, 27)
      ..cubicTo(9, 27, 6, 25.5, 7, 23)
      ..close();
    shape(c, rim, cuteYellowSoft);
    face(c, 24, 32.5, 0.85);
  }

  void _heartFace(Canvas c, double cx, double cy, double w, Color col) {
    shape(c, heartPath(cx, cy, w), col);
    face(c, cx, cy - 1, w / 17);
    _star(c, cx + w + 1, cy - w - 1, 5, cuteYellow);
  }

  void _hearts(Canvas c) {
    shape(c, heartPath(18, 21, 12.5), cutePink2);
    shape(c, heartPath(33, 33, 11), cuteYellow);
    face(c, 33, 32, 0.6);
  }

  void _phone(Canvas c) {
    rrect(c, const Rect.fromLTWH(13, 5, 22, 38), 7, cutePurple);
    rrect(c, const Rect.fromLTWH(17, 11, 14, 22), 4, Colors.white);
    face(c, 24, 21, 0.72);
    c.drawLine(const Offset(21, 38), const Offset(27, 38), line..strokeWidth = 2.6);
  }

  void _lock(Canvas c, Color col, {required bool face}) {
    final shackle = Path()
      ..moveTo(15, 22)
      ..lineTo(15, 17)
      ..cubicTo(15, 10, 19, 6, 24, 6)
      ..cubicTo(29, 6, 33, 10, 33, 17)
      ..lineTo(33, 22);
    c.drawPath(shackle, line..strokeWidth = 4.2);
    rrect(c, const Rect.fromLTWH(9, 20, 30, 22), 8, col);
    if (face) {
      this.face(c, 24, 30, 0.8);
    } else {
      shape(c, heartPath(24, 31, 7.5), Colors.white);
    }
  }

  void _wand(Canvas c) {
    c.drawLine(const Offset(12, 38), const Offset(31, 19),
        line..strokeWidth = 6.5);
    c.drawLine(const Offset(12, 38), const Offset(31, 19),
        Paint()..color = cutePink2..strokeWidth = 3.6..strokeCap = StrokeCap.round);
    _star(c, 35, 13, 9, cuteYellow);
    circle(c, const Offset(13, 14), 3.2, AimelyPalette.rotate(const Color(0xFFFFB3C9)));
    _star(c, 42, 30, 4.5, cutePurple);
  }

  void _star(Canvas c, double cx, double cy, double r, Color col) {
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final ang = -pi / 2 + i * pi / 4;
      final rad = i.isEven ? r : r * 0.42;
      final pt = Offset(cx + rad * cos(ang), cy + rad * sin(ang));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    p.close();
    shape(c, p, col);
  }

  void _walk(Canvas c) {
    circle(c, const Offset(27, 9), 5.5, cuteYellow);
    face(c, 27, 8.5, 0.42);
    final body = Path()
      ..moveTo(25, 16)
      ..lineTo(20, 26)
      ..lineTo(26, 31)
      ..lineTo(28, 41)
      ..moveTo(20, 26)
      ..lineTo(13, 33)
      ..moveTo(24, 19)
      ..lineTo(32, 24)
      ..lineTo(37, 23);
    c.drawPath(body, line..strokeWidth = 4.4);
    shape(c, heartPath(12, 12, 5), AimelyPalette.rotate(const Color(0xFFFFB3C9)));
  }

  void _battery(Canvas c) {
    rrect(c, const Rect.fromLTWH(5, 15, 33, 19), 7, cuteGreen);
    rrect(c, const Rect.fromLTWH(39, 20, 5, 9), 2.5, cuteYellow);
    final bolt = Path()
      ..moveTo(24, 17)
      ..lineTo(17, 26)
      ..lineTo(22.5, 26)
      ..lineTo(20, 33)
      ..lineTo(28.5, 23.5)
      ..lineTo(23, 23.5)
      ..close();
    shape(c, bolt, Colors.white);
  }

  void _wifi(Canvas c) {
    for (final (r, col) in [(17.0, cuteBlue), (11.5, cutePink2), (6.5, cuteYellow)]) {
      c.drawArc(Rect.fromCircle(center: const Offset(24, 34), radius: r),
          pi * 1.18, pi * 0.64, false, line..color = col..strokeWidth = 4.6);
    }
    shape(c, heartPath(24, 37, 5.5), cutePink);
  }

  void _sun(Canvas c) {
    for (var i = 0; i < 8; i++) {
      final a = i * pi / 4;
      c.drawLine(Offset(24 + 15 * cos(a), 24 + 15 * sin(a)),
          Offset(24 + 20 * cos(a), 24 + 20 * sin(a)),
          line..color = AimelyPalette.rotate(const Color(0xFFF0A13C))..strokeWidth = 4);
    }
    circle(c, const Offset(24, 24), 13.5, cuteYellow);
    face(c, 24, 23, 0.85);
  }

  void _home(Canvas c) {
    final roof = Path()
      ..moveTo(7, 24)
      ..lineTo(24, 9)
      ..lineTo(41, 24)
      ..lineTo(36.5, 24)
      ..lineTo(36.5, 40)
      ..lineTo(11.5, 40)
      ..lineTo(11.5, 24)
      ..close();
    shape(c, roof, AimelyPalette.rotate(const Color(0xFFFFC2D4)));
    shape(c, heartPath(24, 29, 8), Colors.white);
    face(c, 24, 28, 0.55);
  }

  void _chat(Canvas c) {
    final p = Path()
      ..moveTo(10, 8)
      ..lineTo(38, 8)
      ..quadraticBezierTo(43, 8, 43, 14)
      ..lineTo(43, 29)
      ..quadraticBezierTo(43, 35, 37, 35)
      ..lineTo(19, 35)
      ..lineTo(10, 43)
      ..lineTo(10, 35)
      ..quadraticBezierTo(5, 35, 5, 29)
      ..lineTo(5, 14)
      ..quadraticBezierTo(5, 8, 10, 8)
      ..close();
    shape(c, p, cuteBlue);
    shape(c, heartPath(24, 21, 8.5), Colors.white);
    face(c, 24, 20, 0.55);
  }

  void _compass(Canvas c) {
    circle(c, const Offset(24, 24), 18, cuteYellowSoft);
    final needle = Path()
      ..moveTo(33, 15)
      ..lineTo(27, 27)
      ..lineTo(15, 33)
      ..lineTo(21, 21)
      ..close();
    shape(c, needle, cutePink2);
    circle(c, const Offset(24, 24), 3.4, Colors.white);
  }

  void _person(Canvas c) {
    circle(c, const Offset(24, 16), 10, cuteYellow);
    face(c, 24, 15, 0.75);
    final body = Path()
      ..moveTo(8, 42)
      ..cubicTo(9, 33, 16, 29, 24, 29)
      ..cubicTo(32, 29, 39, 33, 40, 42)
      ..close();
    shape(c, body, cutePink2);
    shape(c, heartPath(24, 36.5, 5), Colors.white);
  }

  void _bolt(Canvas c) {
    final p = Path()
      ..moveTo(28, 4)
      ..lineTo(13, 27)
      ..lineTo(22, 27)
      ..lineTo(19, 44)
      ..lineTo(36, 20)
      ..lineTo(26.5, 20)
      ..close();
    shape(c, p, cuteYellow);
    face(c, 24, 22, 0.55);
  }

  void _send(Canvas c) {
    final p = Path()
      ..moveTo(6, 24)
      ..lineTo(42, 8)
      ..lineTo(32, 42)
      ..lineTo(24, 31)
      ..close();
    shape(c, p, cutePink2);
    c.drawLine(const Offset(24, 31), const Offset(42, 8), line);
    shape(c, heartPath(20, 21, 4.5), Colors.white);
  }

  void _dice(Canvas c) {
    rrect(c, const Rect.fromLTWH(8, 8, 32, 32), 10, Colors.white);
    for (final o in [const Offset(17, 17), const Offset(31, 17), const Offset(24, 24), const Offset(17, 31), const Offset(31, 31)]) {
      c.drawCircle(o, 3.6, fill(cutePink));
      c.drawCircle(o, 3.6, line..strokeWidth = 2);
    }
  }

  void _cake(Canvas c) {
    rrect(c, const Rect.fromLTWH(8, 26, 32, 15), 6, cutePink2);
    final icing = Path()
      ..moveTo(8, 30)
      ..cubicTo(13, 24, 17, 32, 22, 27)
      ..cubicTo(27, 22, 31, 32, 40, 27)
      ..lineTo(40, 32)
      ..lineTo(8, 32)
      ..close();
    shape(c, icing, Colors.white);
    for (final x in [17.0, 24.0, 31.0]) {
      c.drawLine(Offset(x, 24), Offset(x, 16), line..color = cuteBlue..strokeWidth = 3.6);
      circle(c, Offset(x, 12.5), 3.4, cuteYellow);
    }
    face(c, 24, 36, 0.6);
  }

  void _movie(Canvas c) {
    c.drawLine(const Offset(15, 12), const Offset(21, 5), line..strokeWidth = 3.4);
    c.drawLine(const Offset(33, 12), const Offset(27, 5), line..strokeWidth = 3.4);
    rrect(c, const Rect.fromLTWH(5, 11, 38, 27), 9, cutePink2);
    rrect(c, const Rect.fromLTWH(10, 16, 28, 17), 6, Colors.white);
    final play = Path()
      ..moveTo(21, 19.5)
      ..lineTo(30, 24.5)
      ..lineTo(21, 29.5)
      ..close();
    shape(c, play, cutePink);
    c.drawLine(const Offset(17, 43), const Offset(31, 43), line..strokeWidth = 4);
  }

  void _mic(Canvas c) {
    rrect(c, const Rect.fromLTWH(17, 5, 14, 24), 7, cuteGreen);
    c.drawLine(const Offset(20.5, 13), const Offset(27.5, 13),
        Paint()..color = Colors.white..strokeWidth = 3..strokeCap = StrokeCap.round);
    c.drawLine(const Offset(20.5, 19), const Offset(27.5, 19),
        Paint()..color = Colors.white..strokeWidth = 3..strokeCap = StrokeCap.round);
    final arc = Path()
      ..moveTo(11, 22)
      ..cubicTo(11, 31, 16.5, 36, 24, 36)
      ..cubicTo(31.5, 36, 37, 31, 37, 22);
    c.drawPath(arc, line..strokeWidth = 3.6);
    c.drawLine(const Offset(24, 36), const Offset(24, 42), line..strokeWidth = 3.6);
    c.drawLine(const Offset(16, 43.5), const Offset(32, 43.5), line..strokeWidth = 3.6);
    circle(c, const Offset(13, 11), 3, AimelyPalette.rotate(const Color(0xFFFFB3C9)));
  }

  void _screen(Canvas c) {
    rrect(c, const Rect.fromLTWH(6, 9, 36, 26), 8, cutePurple);
    rrect(c, const Rect.fromLTWH(11, 14, 26, 16), 5, Colors.white);
    circle(c, const Offset(24, 22), 5.5, cuteBlue);
    c.drawCircle(const Offset(24, 22), 2.2, fill(cuteInk));
    c.drawLine(const Offset(17, 41), const Offset(31, 41), line..strokeWidth = 4);
  }

  void _camera(Canvas c) {
    rrect(c, const Rect.fromLTWH(5, 12, 29, 24), 8, cuteBlue);
    final lens = Path()
      ..moveTo(31, 19)
      ..lineTo(42, 13)
      ..lineTo(42, 35)
      ..lineTo(31, 29)
      ..close();
    shape(c, lens, cutePurple);
    shape(c, heartPath(19.5, 24.5, 6.5), Colors.white);
  }

  void _sos(Canvas c) {
    final p = Path()
      ..moveTo(14, 6)
      ..cubicTo(16.5, 6, 18, 11, 17.5, 13.5)
      ..cubicTo(17.2, 15.2, 15.5, 16.2, 16, 18.2)
      ..cubicTo(17.2, 22, 21.5, 26.5, 25.5, 27.5)
      ..cubicTo(27.5, 28, 28.5, 26.2, 30.2, 25.8)
      ..cubicTo(32.8, 25.2, 37, 27.2, 37, 29.5)
      ..cubicTo(37, 35.5, 33, 40.5, 27.5, 40)
      ..cubicTo(16, 38.5, 8.5, 31, 7.5, 19.5)
      ..cubicTo(7, 14, 9.5, 6, 14, 6)
      ..close();
    shape(c, p, cutePink);
    final wave = Path()
      ..moveTo(35, 7)
      ..cubicTo(39, 9, 41.5, 12.5, 42.5, 16.5)
      ..moveTo(31.5, 12)
      ..cubicTo(34, 13.5, 35.8, 15.8, 36.4, 18.6);
    c.drawPath(wave, line..color = AimelyPalette.rotate(const Color(0xFFF0A13C))..strokeWidth = 3.6);
  }

  void _add(Canvas c) {
    circle(c, const Offset(24, 24), 17, cuteGreen);
    c.drawLine(const Offset(24, 15), const Offset(24, 33),
        Paint()..color = Colors.white..strokeWidth = 5..strokeCap = StrokeCap.round);
    c.drawLine(const Offset(15, 24), const Offset(33, 24),
        Paint()..color = Colors.white..strokeWidth = 5..strokeCap = StrokeCap.round);
  }

  void _share(Canvas c) {
    circle(c, const Offset(14, 24), 6.5, cuteYellow);
    circle(c, const Offset(35, 11), 6.5, cutePink2);
    circle(c, const Offset(35, 37), 6.5, cuteBlue);
    c.drawLine(const Offset(19, 20), const Offset(30, 14), line..strokeWidth = 3.4);
    c.drawLine(const Offset(19, 28), const Offset(30, 34), line..strokeWidth = 3.4);
  }

  void _music(Canvas c) {
    c.drawLine(const Offset(20, 36), const Offset(20, 12), line..strokeWidth = 3.6);
    c.drawLine(const Offset(36, 32), const Offset(36, 8), line..strokeWidth = 3.6);
    final beam = Path()
      ..moveTo(20, 12)
      ..lineTo(36, 8)
      ..lineTo(36, 15)
      ..lineTo(20, 19)
      ..close();
    shape(c, beam, cutePurple);
    circle(c, const Offset(15.5, 37), 6, cutePink2);
    circle(c, const Offset(31.5, 33), 6, cuteYellow);
  }

  void _signal(Canvas c) {
    final cols = [cuteGreen, cuteYellow, cutePink2, cutePurple];
    for (var i = 0; i < 4; i++) {
      rrect(c, Rect.fromLTWH(7.0 + i * 9.5, 36.0 - i * 7.5, 7, 7.0 + i * 7.5), 3.5, cols[i]);
    }
  }

  void _bag(Canvas c) {
    final handle = Path()
      ..moveTo(17, 18)
      ..cubicTo(17, 10, 31, 10, 31, 18);
    c.drawPath(handle, line..strokeWidth = 3.8);
    final bag = Path()
      ..moveTo(9, 17)
      ..lineTo(39, 17)
      ..lineTo(36.5, 41)
      ..quadraticBezierTo(36, 44, 32.5, 44)
      ..lineTo(15.5, 44)
      ..quadraticBezierTo(12, 44, 11.5, 41)
      ..close();
    shape(c, bag, cuteYellow);
    face(c, 24, 29, 0.85);
  }

  void _play(Canvas c) {
    circle(c, const Offset(24, 24), 18, cutePink2);
    final p = Path()
      ..moveTo(20, 16)
      ..lineTo(33, 24)
      ..lineTo(20, 32)
      ..close();
    shape(c, p, Colors.white);
  }

  void _pause(Canvas c) {
    circle(c, const Offset(24, 24), 18, cutePink2);
    rrect(c, const Rect.fromLTWH(17, 16, 5.5, 16), 2.75, Colors.white);
    rrect(c, const Rect.fromLTWH(26, 16, 5.5, 16), 2.75, Colors.white);
  }

  void _skip(Canvas c, bool back) {
    circle(c, const Offset(24, 24), 18, cuteYellowSoft);
    final p = Path();
    if (back) {
      p..moveTo(30, 16)..lineTo(19, 24)..lineTo(30, 32)..close();
      shape(c, p, cutePink);
      c.drawLine(const Offset(16, 16), const Offset(16, 32), line..strokeWidth = 4);
    } else {
      p..moveTo(18, 16)..lineTo(29, 24)..lineTo(18, 32)..close();
      shape(c, p, cutePink);
      c.drawLine(const Offset(32, 16), const Offset(32, 32), line..strokeWidth = 4);
    }
  }

  void _chevron(Canvas c) {
    final p = Path()
      ..moveTo(18, 12)
      ..lineTo(32, 24)
      ..lineTo(18, 36);
    c.drawPath(p, line..color = AimelyPalette.rotate(const Color(0xFFE5A9BD))..strokeWidth = 5.5);
  }

  void _moon(Canvas c) {
    final p = Path()
      ..moveTo(32, 6)
      ..cubicTo(18, 9, 10, 18, 10, 27)
      ..cubicTo(10, 38, 19, 44, 31, 43)
      ..cubicTo(22, 38, 18, 31, 18.5, 23)
      ..cubicTo(19, 15, 24, 9, 32, 6)
      ..close();
    shape(c, p, cuteYellow);
    _star(c, 37, 13, 5, cutePink2);
  }

  void _check(Canvas c) {
    circle(c, const Offset(24, 24), 17, cuteGreen);
    final p = Path()
      ..moveTo(16, 24.5)
      ..lineTo(22, 30.5)
      ..lineTo(33, 18);
    c.drawPath(p,
        Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }
  void _book(Canvas c) {
    rrect(c, const Rect.fromLTWH(10, 8, 28, 34), 5, cutePink2);
    rrect(c, const Rect.fromLTWH(15, 8, 23, 34), 4, Colors.white);
    shape(c, heartPath(26.5, 20, 7), cutePink);
    for (final y in [29.0, 34.0]) {
      c.drawLine(Offset(20, y), Offset(33, y), line..strokeWidth = 2.2);
    }
  }
  void _hug(Canvas c) {
    circle(c, const Offset(17, 18), 9, cuteYellow);
    circle(c, const Offset(31, 18), 9, cuteBlue);
    face(c, 17, 17, 0.7); face(c, 31, 17, 0.7);
    shape(c, heartPath(24, 33, 11), cutePink);
  }
  void _jar(Canvas c) {
    circle(c, const Offset(24, 12), 8, cuteYellow);
    c.drawCircle(const Offset(24, 12), 4.5, fill(Colors.white));
    final p = Path()..moveTo(13, 20)..lineTo(35, 20)..cubicTo(40, 27, 39, 40, 32, 42)..lineTo(16, 42)..cubicTo(9, 40, 8, 27, 13, 20)..close();
    shape(c, p, cuteGreenSoft);
    shape(c, heartPath(24, 32, 8), cutePink2);
  }
  void _game(Canvas c) {
    rrect(c, const Rect.fromLTWH(6, 15, 36, 22), 11, cutePurple);
    c.drawLine(const Offset(16, 21), const Offset(16, 31), Paint()..color=Colors.white..strokeWidth=3.4..strokeCap=StrokeCap.round);
    c.drawLine(const Offset(11, 26), const Offset(21, 26), Paint()..color=Colors.white..strokeWidth=3.4..strokeCap=StrokeCap.round);
    circle(c, const Offset(31, 22), 3.4, cuteYellow);
    circle(c, const Offset(36, 28), 3.4, cutePink);
  }
  void _mood(Canvas c) {
    circle(c, const Offset(24, 24), 17, cuteYellow);
    face(c, 24, 22, 1.15);
  }
  void _calendar(Canvas c) {
    rrect(c, const Rect.fromLTWH(8, 11, 32, 31), 6, Colors.white);
    rrect(c, const Rect.fromLTWH(8, 11, 32, 10), 5, cutePink2);
    shape(c, heartPath(24, 31, 8), cutePink);
  }
  void _mail(Canvas c) {
    rrect(c, const Rect.fromLTWH(7, 13, 34, 24), 6, cuteBlueSoft);
    final p = Path()..moveTo(8, 15)..lineTo(24, 27)..lineTo(40, 15);
    c.drawPath(p, line..strokeWidth = 2.6);
    shape(c, heartPath(24, 32, 5), cutePink);
  }

  // ----- 心情脸: 每种心情一张脸 -----
  void _moodFace(Canvas c, String m) {
    final col = switch (m) {
      'happy' => cuteYellow, 'sweet' => AimelyPalette.rotate(const Color(0xFFFFC2D4)),
      'calm' => const Color(0xFFBDEBD0), 'tired' => const Color(0xFFD9D2F7),
      'miss' => const Color(0xFFFFD9B8), _ => const Color(0xFFBFE0FF),
    };
    circle(c, const Offset(24, 25), 16.5, col);
    void blush() {
      c.drawCircle(const Offset(14.5, 29), 3, fill(AimelyPalette.rotate(const Color(0xFFFFB3C9))));
      c.drawCircle(const Offset(33.5, 29), 3, fill(AimelyPalette.rotate(const Color(0xFFFFB3C9))));
    }
    void arcEye(double x, bool up) {
      final p = Path()..moveTo(x - 3.4, 23)..quadraticBezierTo(x, up ? 18.6 : 27, x + 3.4, 23);
      c.drawPath(p, line..strokeWidth = 2.8);
    }
    switch (m) {
      case 'happy':
        arcEye(17.5, true); arcEye(30.5, true); blush();
        final mouth = Path()..moveTo(17, 28.5)..quadraticBezierTo(24, 38, 31, 28.5)..quadraticBezierTo(24, 32.5, 17, 28.5)..close();
        shape(c, mouth, const Color(0xFF8A4B5E));
        _star(c, 40, 9, 5, cutePink2); _star(c, 8, 12, 4, cutePurple);
      case 'sweet':
        shape(c, heartPath(17.5, 22.5, 5), cutePink);
        shape(c, heartPath(30.5, 22.5, 5), cutePink); blush();
        final p = Path()..moveTo(20, 30)..quadraticBezierTo(24, 34, 28, 30);
        c.drawPath(p, line..strokeWidth = 2.8);
        shape(c, heartPath(40, 10, 5.5), cutePink2);
        shape(c, heartPath(8, 13, 4), cuteYellow);
      case 'calm':
        arcEye(17.5, false); arcEye(30.5, false); blush();
        final p = Path()..moveTo(21, 30.5)..quadraticBezierTo(24, 32.8, 27, 30.5);
        c.drawPath(p, line..strokeWidth = 2.6);
        final leaf = Path()..moveTo(30, 9)..cubicTo(34, 3, 40, 4, 41, 4)..cubicTo(40, 10, 36, 13, 30, 9)..close();
        shape(c, leaf, cuteGreen);
      case 'tired':
        c.drawLine(const Offset(14, 23), const Offset(21, 23), line..strokeWidth = 2.8);
        c.drawLine(const Offset(27, 23), const Offset(34, 23), line..strokeWidth = 2.8);
        final yawn = Path()..addOval(const Rect.fromLTWH(20, 28, 8, 9));
        shape(c, yawn, const Color(0xFF8A6BA8));
        for (final (x, y, s) in [(36.0, 12.0, 5.0), (41.0, 5.0, 3.6)]) {
          final z = Path()..moveTo(x - s / 2, y - s / 2)..lineTo(x + s / 2, y - s / 2)..lineTo(x - s / 2, y + s / 2)..lineTo(x + s / 2, y + s / 2);
          c.drawPath(z, line..color = cutePurple..strokeWidth = 2.4);
        }
      case 'miss':
        c.drawCircle(const Offset(18.5, 21), 2.1, fill(cuteInk));
        c.drawCircle(const Offset(31.5, 21), 2.1, fill(cuteInk)); blush();
        final p = Path()..moveTo(20.5, 31)..quadraticBezierTo(24, 33.6, 27.5, 31);
        c.drawPath(p, line..strokeWidth = 2.6);
        circle(c, const Offset(37, 15), 2.6, Colors.white);
        circle(c, const Offset(41, 9), 6.5, Colors.white);
        shape(c, heartPath(41, 9.5, 4.2), cutePink);
      default: // sad 小委屈
        c.drawCircle(const Offset(17.5, 23), 2.4, fill(cuteInk));
        c.drawCircle(const Offset(30.5, 23), 2.4, fill(cuteInk));
        c.drawCircle(const Offset(18.3, 22.2), 0.9, fill(Colors.white));
        c.drawCircle(const Offset(31.3, 22.2), 0.9, fill(Colors.white));
        final brow = Path()..moveTo(13.5, 17.5)..lineTo(20, 19.5)..moveTo(34.5, 17.5)..lineTo(28, 19.5);
        c.drawPath(brow, line..strokeWidth = 2.4);
        final wave = Path()..moveTo(19, 33)..quadraticBezierTo(21.5, 30.8, 24, 33)..quadraticBezierTo(26.5, 35.2, 29, 33);
        c.drawPath(wave, line..strokeWidth = 2.6);
        for (final x in [11.0, 37.0]) {
          final drop = Path()..moveTo(x, 25)..cubicTo(x - 3, 30, x - 2.4, 34, x, 34)..cubicTo(x + 2.4, 34, x + 3, 30, x, 25)..close();
          shape(c, drop, cuteBlue);
        }
    }
  }
  // ----- 专属功能图标 -----
  void _rings(Canvas c) {
    circle(c, const Offset(18, 29), 11, Colors.transparent);
    c.drawCircle(const Offset(18, 29), 11, line..color = AimelyPalette.rotate(const Color(0xFFF0A13C))..strokeWidth = 4.4);
    c.drawCircle(const Offset(31, 29), 11, line..color = cutePink..strokeWidth = 4.4);
    _star(c, 24, 10, 7, cuteBlue);
  }
  void _weather(Canvas c) {
    circle(c, const Offset(17, 16), 8, cuteYellow); face(c, 17, 15, 0.5);
    final cloud = Path()..moveTo(13, 38)..cubicTo(7, 38, 6, 30, 12, 28)..cubicTo(14, 21, 24, 20, 28, 25)..cubicTo(36, 23, 41, 29, 39, 34)..cubicTo(38, 37, 35, 38, 31, 38)..close();
    shape(c, cloud, Colors.white);
  }
  void _gift(Canvas c) {
    rrect(c, const Rect.fromLTWH(10, 20, 28, 22), 5, cutePink2);
    rrect(c, const Rect.fromLTWH(7, 14, 34, 9), 4, cutePurple);
    c.drawLine(const Offset(24, 14), const Offset(24, 42), Paint()..color = cuteYellow..strokeWidth = 5);
    circle(c, const Offset(17, 10), 5.5, Colors.transparent);
    c.drawCircle(const Offset(17, 10), 5.5, line..color = cutePink..strokeWidth = 3.4);
    c.drawCircle(const Offset(31, 10), 5.5, line..color = cutePink..strokeWidth = 3.4);
  }
  void _wheel(Canvas c) {
    final cols = [cutePink2, cuteYellow, cuteGreen, cuteBlue, cutePurple, AimelyPalette.rotate(const Color(0xFFFFB3C9))];
    for (var i = 0; i < 6; i++) {
      final p = Path()..moveTo(24, 25)..arcTo(Rect.fromCircle(center: const Offset(24, 25), radius: 17), i * pi / 3, pi / 3, false)..close();
      shape(c, p, cols[i]);
    }
    circle(c, const Offset(24, 25), 5.5, Colors.white); face(c, 24, 24, 0.42);
    final tri = Path()..moveTo(20, 3)..lineTo(28, 3)..lineTo(24, 10)..close();
    shape(c, tri, cutePink);
  }
  void _crown(Canvas c) {
    final p = Path()..moveTo(8, 36)..lineTo(7, 16)..lineTo(17, 25)..lineTo(24, 11)..lineTo(31, 25)..lineTo(41, 16)..lineTo(40, 36)..close();
    shape(c, p, cuteYellow);
    rrect(c, const Rect.fromLTWH(8, 36, 32, 6), 3, cutePink2);
    shape(c, heartPath(24, 29, 6), cutePink);
    circle(c, const Offset(7, 13), 3.4, cuteBlue);
    circle(c, const Offset(24, 8), 3.6, cutePink2);
    circle(c, const Offset(41, 13), 3.4, cuteGreen);
  }
  void _coin(Canvas c) {
    circle(c, const Offset(24, 24), 17, cuteYellow);
    c.drawCircle(const Offset(24, 24), 12.5, line..color = AimelyPalette.rotate(const Color(0xFFF0A13C))..strokeWidth = 2.4);
    shape(c, heartPath(24, 24.5, 8), AimelyPalette.rotate(const Color(0xFFF0A13C)));
    _star(c, 40, 9, 4.5, cutePink2);
  }
  void _save(Canvas c) {
    final p = Path()..moveTo(13, 6)..lineTo(35, 6)..lineTo(35, 42)..lineTo(24, 33)..lineTo(13, 42)..close();
    shape(c, p, cuteGreen); face(c, 24, 19, 0.8);
  }
  void _key(Canvas c) {
    circle(c, const Offset(16, 24), 10, cuteYellow);
    shape(c, heartPath(16, 24.5, 5.5), Colors.white);
    c.drawLine(const Offset(24, 24), const Offset(42, 24), line..strokeWidth = 5);
    c.drawLine(const Offset(36, 24), const Offset(36, 32), line..strokeWidth = 4.4);
    c.drawLine(const Offset(42, 24), const Offset(42, 30), line..strokeWidth = 4.4);
  }
  void _brokenHeart(Canvas c) {
    final left = Path()..moveTo(24, 41)..cubicTo(8, 30, 8, 14, 17, 11)..cubicTo(21, 10, 24, 14, 24, 18)..lineTo(20, 23)..lineTo(25, 27)..lineTo(21, 32)..close();
    final right = Path()..moveTo(27, 41)..cubicTo(40, 31, 41, 15, 32, 11.5)..cubicTo(28.5, 10.5, 26, 13, 25.5, 17)..lineTo(22.5, 22)..lineTo(27.5, 26.5)..lineTo(23.5, 31.5)..close();
    shape(c, left, cutePink2); shape(c, right, AimelyPalette.rotate(const Color(0xFFD9A7BC)));
    c.drawCircle(const Offset(15, 22), 1.8, fill(cuteInk));
    c.drawCircle(const Offset(34, 22), 1.8, fill(cuteInk));
  }
  void _hourglass(Canvas c) {
    c.drawLine(const Offset(13, 6), const Offset(35, 6), line..strokeWidth = 4.6);
    c.drawLine(const Offset(13, 42), const Offset(35, 42), line..strokeWidth = 4.6);
    final glass = Path()..moveTo(15, 8)..cubicTo(15, 18, 21, 20, 24, 24)..cubicTo(27, 20, 33, 18, 33, 8)..moveTo(15, 40)..cubicTo(15, 30, 21, 28, 24, 24)..cubicTo(27, 28, 33, 30, 33, 40);
    c.drawPath(glass, line..strokeWidth = 3);
    shape(c, heartPath(24, 35, 6), cutePink2);
    c.drawCircle(const Offset(24, 15), 2.4, fill(cuteYellow));
  }
  void _photo(Canvas c) {
    rrect(c, const Rect.fromLTWH(7, 10, 34, 29), 6, Colors.white);
    circle(c, const Offset(16, 19), 4, cuteYellow);
    final hill = Path()..moveTo(9, 37)..lineTo(20, 25)..lineTo(27, 32)..lineTo(32, 27)..lineTo(39, 37)..close();
    shape(c, hill, cuteGreen);
    shape(c, heartPath(34, 17, 4.5), cutePink);
  }
  void _flag(Canvas c) {
    c.drawLine(const Offset(13, 5), const Offset(13, 43), line..strokeWidth = 4);
    final p = Path()..moveTo(13, 7)..cubicTo(21, 4, 27, 10, 38, 7)..lineTo(38, 21)..cubicTo(27, 24, 21, 18, 13, 21)..close();
    shape(c, p, cutePink2); face(c, 26, 13.5, 0.6);
  }
  void _pen(Canvas c) {
    final p = Path()..moveTo(33, 6)..lineTo(42, 15)..lineTo(20, 37)..lineTo(9, 40)..lineTo(12, 29)..close();
    shape(c, p, cuteYellow);
    c.drawLine(const Offset(29, 10), const Offset(38, 19), line..strokeWidth = 3);
    shape(c, heartPath(15, 34, 4), cutePink);
  }
  void _support(Canvas c) {
    final band = Path()..moveTo(10, 30)..cubicTo(10, 13, 38, 13, 38, 30);
    c.drawPath(band, line..strokeWidth = 4.6);
    rrect(c, const Rect.fromLTWH(6, 27, 10, 15), 5, cuteBlue);
    rrect(c, const Rect.fromLTWH(32, 27, 10, 15), 5, cuteBlue);
    final mic = Path()..moveTo(37, 42)..cubicTo(33, 45, 27, 45, 24, 43);
    c.drawPath(mic, line..strokeWidth = 3.6);
    circle(c, const Offset(22, 43), 3.4, cutePink);
    face(c, 24, 27, 0.75);
  }
  void _cube(Canvas c) {
    final top = Path()..moveTo(24, 5)..lineTo(40, 14)..lineTo(24, 23)..lineTo(8, 14)..close();
    final left = Path()..moveTo(8, 14)..lineTo(24, 23)..lineTo(24, 42)..lineTo(8, 33)..close();
    final right = Path()..moveTo(40, 14)..lineTo(24, 23)..lineTo(24, 42)..lineTo(40, 33)..close();
    shape(c, left, cutePink2); shape(c, right, cutePurple); shape(c, top, cuteYellow);
    face(c, 24, 14, 0.55);
  }
  void _update(Canvas c) {
    final arc = Path()..arcTo(Rect.fromCircle(center: const Offset(24, 25), radius: 15), -0.4, 4.4, false);
    c.drawPath(arc, line..color = cuteBlue..strokeWidth = 5);
    final tri = Path()..moveTo(38, 8)..lineTo(41, 19)..lineTo(30, 16)..close();
    shape(c, tri, cutePink);
    shape(c, heartPath(24, 25.5, 7), cutePink2);
  }
  void _shield(Canvas c) {
    final p = Path()..moveTo(24, 5)..lineTo(39, 11)..cubicTo(39, 26, 33, 37, 24, 43)..cubicTo(15, 37, 9, 26, 9, 11)..close();
    shape(c, p, cuteBlue); shape(c, heartPath(24, 24, 9), Colors.white); face(c, 24, 23, 0.6);
  }
  void _bell(Canvas c) {
    final p = Path()..moveTo(14, 36)..cubicTo(14, 24, 17, 13, 24, 13)..cubicTo(31, 13, 34, 24, 34, 36)..lineTo(38, 40)..lineTo(10, 40)..close();
    shape(c, p, cuteYellow); circle(c, const Offset(24, 10), 4, cutePink2);
    circle(c, const Offset(24, 43), 3.6, cutePink); face(c, 24, 27, 0.7);
  }
  void _trophy(Canvas c) {
    final cup = Path()..moveTo(14, 7)..lineTo(34, 7)..cubicTo(34, 20, 30, 27, 24, 27)..cubicTo(18, 27, 14, 20, 14, 7)..close();
    shape(c, cup, cuteYellow);
    c.drawArc(const Rect.fromLTWH(5, 9, 14, 14), 1.4, 3.2, false, line..color = AimelyPalette.rotate(const Color(0xFFF0A13C))..strokeWidth = 3.6);
    c.drawArc(const Rect.fromLTWH(29, 9, 14, 14), -1.5, 3.2, false, line..color = AimelyPalette.rotate(const Color(0xFFF0A13C))..strokeWidth = 3.6);
    shape(c, heartPath(24, 16.5, 6), cutePink);
    c.drawLine(const Offset(24, 27), const Offset(24, 35), line..strokeWidth = 4.4);
    rrect(c, const Rect.fromLTWH(14, 35, 20, 7), 3.5, cutePink2);
  }
  void _target(Canvas c) {
    circle(c, const Offset(22, 26), 16, Colors.white);
    circle(c, const Offset(22, 26), 11, cutePink2);
    circle(c, const Offset(22, 26), 6, Colors.white);
    shape(c, heartPath(22, 26.5, 4), cutePink);
    c.drawLine(const Offset(40, 8), const Offset(25, 23), line..strokeWidth = 3.6);
    final fletch = Path()..moveTo(40, 8)..lineTo(33, 8)..lineTo(40, 15)..close();
    shape(c, fletch, cuteBlue);
  }
  void _swap(Canvas c) {
    final a = Path()..moveTo(10, 18)..lineTo(32, 18)..moveTo(27, 12)..lineTo(34, 18)..lineTo(27, 24);
    final b = Path()..moveTo(38, 32)..lineTo(16, 32)..moveTo(21, 26)..lineTo(14, 32)..lineTo(21, 38);
    c.drawPath(a, line..color = cutePink..strokeWidth = 4.6);
    c.drawPath(b, line..color = cuteBlue..strokeWidth = 4.6);
    circle(c, const Offset(24, 25), 4.6, cuteYellow);
  }
  void _linkPair(Canvas c) {
    final a = RRect.fromRectAndRadius(const Rect.fromLTWH(6, 15, 24, 15), const Radius.circular(7.5));
    final b = RRect.fromRectAndRadius(const Rect.fromLTWH(18, 22, 24, 15), const Radius.circular(7.5));
    c.save(); c.translate(18, 22.5); c.rotate(-0.6); c.translate(-18, -22.5);
    c.drawRRect(a, line..color = cutePink..strokeWidth = 5); c.restore();
    c.save(); c.translate(30, 29.5); c.rotate(-0.6); c.translate(-30, -29.5);
    c.drawRRect(b, line..color = cuteBlue..strokeWidth = 5); c.restore();
    shape(c, heartPath(24, 25.5, 5), cuteYellow);
  }
  void _group(Canvas c) {
    circle(c, const Offset(17, 18), 8, cuteYellow); face(c, 17, 17, 0.6);
    circle(c, const Offset(33, 18), 8, cuteBlue); face(c, 33, 17, 0.6);
    final b1 = Path()..moveTo(6, 42)..cubicTo(7, 33, 12, 29, 17, 29)..cubicTo(21, 29, 24, 32, 25, 42)..close();
    final b2 = Path()..moveTo(24, 42)..cubicTo(25, 33, 29, 29, 33, 29)..cubicTo(38, 29, 42, 33, 43, 42)..close();
    shape(c, b1, cutePink2); shape(c, b2, cutePurple);
  }
  void _globe(Canvas c) {
    circle(c, const Offset(24, 24), 17, cuteBlueSoft);
    c.drawCircle(const Offset(24, 24), 17, line);
    c.drawOval(const Rect.fromLTWH(16, 7, 16, 34), line..strokeWidth = 2.2);
    c.drawLine(const Offset(7.5, 24), const Offset(40.5, 24), line..strokeWidth = 2.2);
    shape(c, heartPath(24, 24.5, 6), cutePink);
  }
  void _truth(Canvas c) {
    final p = Path()..moveTo(24, 42)..cubicTo(10, 32, 8, 18, 15, 12)..cubicTo(19.5, 8.5, 24, 12, 24, 16)..cubicTo(24, 12, 28.5, 8.5, 33, 12)..cubicTo(40, 18, 38, 32, 24, 42)..close();
    shape(c, p, cutePink2);
    final q = Path()..moveTo(19, 19)..cubicTo(19, 14.5, 29, 14.5, 28.5, 19)..cubicTo(28, 22.5, 24, 22.5, 24, 26);
    c.drawPath(q, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 3.6..strokeCap = StrokeCap.round);
    c.drawCircle(const Offset(24, 30.5), 2.2, fill(Colors.white));
  }
  void _quiz(Canvas c) {
    circle(c, const Offset(24, 24), 17, cutePurple);
    final q = Path()..moveTo(17, 18)..cubicTo(17, 11, 31, 11, 30.5, 18)..cubicTo(30, 23, 24, 23, 24, 28);
    c.drawPath(q, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 4.4..strokeCap = StrokeCap.round);
    c.drawCircle(const Offset(24, 34), 2.6, fill(cuteYellow));
    _star(c, 40, 8, 4, cuteYellow);
  }
  void _meet(Canvas c) {
    rrect(c, const Rect.fromLTWH(8, 12, 32, 30), 6, Colors.white);
    rrect(c, const Rect.fromLTWH(8, 12, 32, 10), 5, cuteBlue);
    c.drawLine(const Offset(16, 8), const Offset(16, 16), line..strokeWidth = 3.6);
    c.drawLine(const Offset(32, 8), const Offset(32, 16), line..strokeWidth = 3.6);
    shape(c, heartPath(24, 32, 8), cutePink);
    _star(c, 39, 36, 4.5, cuteYellow);
  }
  void _stamp(Canvas c) {
    rrect(c, const Rect.fromLTWH(11, 26, 26, 10), 4, cutePink2);
    rrect(c, const Rect.fromLTWH(8, 36, 32, 7), 3.5, cutePurple);
    circle(c, const Offset(24, 16), 8.5, cuteYellow); face(c, 24, 15, 0.65);
    c.drawLine(const Offset(24, 24), const Offset(24, 27), line..strokeWidth = 4);
  }
  void _sunrise(Canvas c) {
    for (final a in [-2.6, -2.0, -1.57, -1.15, -0.55]) {
      c.drawLine(Offset(24 + 15 * cos(a), 30 + 15 * sin(a)), Offset(24 + 19.5 * cos(a), 30 + 19.5 * sin(a)), line..color = AimelyPalette.rotate(const Color(0xFFF0A13C))..strokeWidth = 3.8);
    }
    final sun = Path()..arcTo(Rect.fromCircle(center: const Offset(24, 30), radius: 12), pi, pi, false)..close();
    shape(c, sun, cuteYellow); face(c, 24, 27, 0.7);
    c.drawLine(const Offset(6, 36), const Offset(42, 36), line..color = cuteGreen..strokeWidth = 4.4);
    shape(c, heartPath(24, 40, 4.5), cutePink);
  }
  void _ticket(Canvas c) {
    final p = Path()..moveTo(7, 15)..lineTo(41, 15)..cubicTo(36, 20, 36, 28, 41, 33)..lineTo(7, 33)..cubicTo(12, 28, 12, 20, 7, 15)..close();
    shape(c, p, cuteYellow);
    c.drawLine(const Offset(30, 17), const Offset(30, 31), line..strokeWidth = 2.2);
    shape(c, heartPath(18, 24.5, 6), cutePink);
  }
  void _rainbow(Canvas c) {
    for (final (r, col) in [(17.0, cutePink2), (12.5, cuteYellow), (8.0, cuteGreen)]) {
      c.drawArc(Rect.fromCircle(center: const Offset(24, 34), radius: r), pi, pi, false, line..color = col..strokeWidth = 4.6);
    }
    circle(c, const Offset(8, 35), 6, Colors.white);
    circle(c, const Offset(40, 35), 6, Colors.white);
    shape(c, heartPath(24, 36, 5), cutePink);
  }
  void _cloud(Canvas c) {
    final p = Path()
      ..moveTo(13, 36)
      ..cubicTo(6, 36, 5, 28, 10, 25)
      ..cubicTo(11, 17, 19, 13, 25, 16)
      ..cubicTo(30, 12, 38, 16, 38, 23)
      ..cubicTo(44, 26, 43, 36, 36, 36)
      ..close();
    shape(c, p, Colors.white);
    face(c, 24, 27, 0.8);
    shape(c, heartPath(38, 12, 4.5), cutePink2);
  }
  void _bow(Canvas c) {
    final left = Path()
      ..moveTo(23, 24)
      ..cubicTo(14, 12, 5, 13, 6, 21)
      ..cubicTo(7, 29, 15, 31, 23, 27)
      ..close();
    final right = Path()
      ..moveTo(25, 24)
      ..cubicTo(34, 12, 43, 13, 42, 21)
      ..cubicTo(41, 29, 33, 31, 25, 27)
      ..close();
    shape(c, left, cutePink2);
    shape(c, right, cutePink2);
    final tailL = Path()
      ..moveTo(21, 29)..lineTo(15, 41)..lineTo(21, 38)..lineTo(24, 42)..lineTo(24, 30)..close();
    final tailR = Path()
      ..moveTo(27, 29)..lineTo(33, 41)..lineTo(27, 38)..lineTo(24, 42)..lineTo(24, 30)..close();
    shape(c, tailL, cutePink);
    shape(c, tailR, cutePink);
    circle(c, const Offset(24, 25), 5.5, cuteYellow);
    face(c, 24, 24.4, 0.42);
  }
  void _flower(Canvas c) {
    for (var i = 0; i < 5; i++) {
      final a = -pi / 2 + i * 2 * pi / 5;
      circle(c, Offset(24 + 11 * cos(a), 24 + 11 * sin(a)), 8.5, cutePink2);
    }
    circle(c, const Offset(24, 24), 9, cuteYellow);
    face(c, 24, 23, 0.72);
  }
  void _candy(Canvas c) {
    final wl = Path()
      ..moveTo(15, 24)..lineTo(5, 15)..cubicTo(8, 21, 8, 27, 5, 33)..close();
    final wr = Path()
      ..moveTo(33, 24)..lineTo(43, 15)..cubicTo(40, 21, 40, 27, 43, 33)..close();
    shape(c, wl, cuteYellow);
    shape(c, wr, cutePurple);
    circle(c, const Offset(24, 24), 12, cutePink2);
    c.drawArc(Rect.fromCircle(center: const Offset(24, 24), radius: 7),
        -0.6, 2.2, false, line..color = Colors.white..strokeWidth = 3.4);
    face(c, 24, 24, 0.66);
  }
  void _cherry(Canvas c) {
    final stem = Path()
      ..moveTo(17, 30)..cubicTo(18, 18, 26, 11, 34, 9)
      ..moveTo(33, 33)..cubicTo(33, 22, 34, 14, 34, 9);
    c.drawPath(stem, line..color = cuteGreenDeep..strokeWidth = 3.2);
    final leaf = Path()
      ..moveTo(34, 9)..cubicTo(38, 3, 45, 4, 44, 10)..cubicTo(40, 14, 35, 13, 34, 9)..close();
    shape(c, leaf, cuteGreen);
    circle(c, const Offset(16, 34), 10, cutePink);
    circle(c, const Offset(33, 36), 9, AimelyPalette.rotate(const Color(0xFFE5486C)));
    face(c, 16, 33, 0.62);
    c.drawCircle(const Offset(30, 32.5), 2, fill(Colors.white));
  }
}
