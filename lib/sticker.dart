// 手绘贴纸风全局 UI: 粗描边+实心填色+小脸腮红的贴纸图标,
// 奶油粉渐变底+云朵色块, 大圆角白描边卡片, 粉色药丸标签, 胶囊导航。
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';

const cuteInk = Color(0xFF5B4350);
const cuteSub = Color(0xFFB08D9C);
const cutePink = Color(0xFFFF7D9C);
const cutePink2 = Color(0xFFFF8FAB);
const cutePinkSoft = Color(0xFFFFE3EC);
const cuteYellow = Color(0xFFFFCF6B);
const cuteYellowSoft = Color(0xFFFFF3D6);
const cutePurple = Color(0xFFB8A7F5);
const cutePurpleSoft = Color(0xFFECE6FF);
const cuteGreen = Color(0xFF6FD68F);
const cuteGreenSoft = Color(0xFFE2F7E8);
const cuteBlue = Color(0xFF7CC7FF);
const cuteBlueSoft = Color(0xFFE1EFFF);

/// 全局背景: 奶油粉渐变 + 柔光色块 + 云朵 + 小爱心
class CuteBackground extends StatelessWidget {
  const CuteBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF3F6), Color(0xFFFFF9F1), Color(0xFFFFF6FB)],
            stops: [0, 0.55, 1],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: CustomPaint(painter: _DecoPainter())),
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
    blob(Offset(size.width - 10, -30), 110, const Color(0xFFFFD9E6));
    blob(Offset(-50, size.height * 0.38), 85, const Color(0xFFFFECC9));
    blob(Offset(size.width + 20, size.height * 0.85), 75, const Color(0xFFE4DCFF));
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

    heart(Offset(size.width - 34, 150), 0.8, cutePink2);
    heart(Offset(26, 210), 0.6, cuteYellow);
    heart(Offset(size.width - 26, size.height * 0.62), 0.65, cutePurple);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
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
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
              color: cutePink.withValues(alpha: 0.20),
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
              color: solid ? Colors.white : const Color(0xFFF06A93),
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
            gradient: secondary
                ? const LinearGradient(colors: [Colors.white, Color(0xFFFFF3F6)])
                : const LinearGradient(colors: [Color(0xFFFF9EB8), cutePink]),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white, width: 2),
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
                      color: secondary ? const Color(0xFFF06A93) : Colors.white,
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
                ? const LinearGradient(colors: [Color(0xFFFF9EB8), cutePink])
                : const LinearGradient(colors: [Color(0xFFFFD9E6), Color(0xFFFFE3EC)]),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white, width: 2),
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
  const CuteProgressBar({super.key, required this.value, this.color = cutePink});
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        height: 12,
        decoration: BoxDecoration(
            color: const Color(0xFFFFE1EA),
            borderRadius: BorderRadius.circular(999)),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: value.clamp(0, 1),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [Color.lerp(color, Colors.white, 0.35)!, color]),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      );
}

class CuteRing extends StatelessWidget {
  const CuteRing({super.key, required this.value, required this.child, this.size = 104, this.color = cuteGreen});
  final double value;
  final Widget child;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
                size: Size(size, size),
                painter: _RingPainter(value.clamp(0, 1), color)),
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
  bool shouldRepaint(covariant _RingPainter old) => old.v != v;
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
                    ? const [Color(0xFF9EC9F5), Color(0xFF5B9BD5)]
                    : const [Color(0xFFFFC2D4), cutePink2],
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
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900, color: cuteInk),
                  child: header!),
            ),
          CuteCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    const Divider(
                        height: 1, indent: 18, endIndent: 18, color: Color(0xFFFFE9F0)),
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
                          style: const TextStyle(
                              fontSize: 15.5,
                              height: 1.3,
                              fontWeight: FontWeight.w800,
                              color: cuteInk),
                          child: title),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: DefaultTextStyle.merge(
                              style: const TextStyle(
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
      hintStyle: const TextStyle(color: Color(0xFFC4A3B1)),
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
          borderSide: const BorderSide(color: cutePink2, width: 2)),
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
    Icons.favorite_border: 'heart', Icons.favorite: 'heart',
    Icons.phone_android_outlined: 'phone', Icons.lock_outline: 'lock',
    Icons.build_outlined: 'wand', Icons.link: 'hearts',
    Icons.directions_walk: 'walk', Icons.battery_charging_full: 'battery',
    Icons.wifi: 'wifi', Icons.wb_sunny_outlined: 'sun',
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
    Icons.chevron_right: 'chevron', Icons.photo_library_outlined: 'camera',
    Icons.checklist_outlined: 'check', Icons.star_outline: 'star',
    Icons.star: 'star', Icons.star_border: 'star',
    Icons.menu_book_outlined: 'book', Icons.volunteer_activism_outlined: 'hug',
    Icons.savings_outlined: 'jar', Icons.sports_esports_outlined: 'game',
    Icons.mood_outlined: 'mood', Icons.calendar_month_outlined: 'calendar',
    Icons.cake_outlined: 'cake', Icons.mail_outline: 'mail',
    Icons.favorite_outline: 'heart', Icons.emoji_emotions_outlined: 'mood',
  };
  return m[icon] ?? 'heart';
}

class _StickerPainter extends CustomPainter {
  _StickerPainter(this.kind);
  final String kind;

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
      default: _heartFace(canvas, 24, 24, 17, cutePink2);
    }
  }

  @override
  bool shouldRepaint(covariant _StickerPainter old) => old.kind != kind;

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
        fill(const Color(0xFFFFB3C9)));
    c.drawCircle(Offset(cx + 9.5 * s, cy + 3.6 * s), 2.7 * s,
        fill(const Color(0xFFFFB3C9)));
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
    shape(c, heartPath(12, 38, 8), const Color(0xFFFFB3C9));
    circle(c, const Offset(38, 10), 7, cuteBlue);
    shape(c, heartPath(38, 10.5, 4), Colors.white);
  }

  void _bowl(Canvas c) {
    for (final x in [17.0, 26.0, 35.0]) {
      final steam = Path()
        ..moveTo(x, 16)
        ..cubicTo(x - 2.5, 13, x + 2.5, 11.5, x, 8);
      c.drawPath(steam, line..color = const Color(0xFFF06A93)..strokeWidth = 3);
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
    circle(c, const Offset(13, 14), 3.2, const Color(0xFFFFB3C9));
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
    shape(c, heartPath(12, 12, 5), const Color(0xFFFFB3C9));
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
          line..color = const Color(0xFFF0A13C)..strokeWidth = 4);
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
    shape(c, roof, const Color(0xFFFFC2D4));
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
    circle(c, const Offset(13, 11), 3, const Color(0xFFFFB3C9));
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
    c.drawPath(wave, line..color = const Color(0xFFF0A13C)..strokeWidth = 3.6);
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
    c.drawPath(p, line..color = const Color(0xFFE5A9BD)..strokeWidth = 5.5);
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
}
