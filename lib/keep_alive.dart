// 后台保活: 前台服务常驻通知 + 后台消息系统通知 (安卓原生, 见 android-src/)
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AimelyKeepAlive {
  static const _ch = MethodChannel('com.xiaofangkuai.couple_space/keepalive');
  static bool get _ok => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> start() async {
    if (!_ok) return false;
    try { return await _ch.invokeMethod<bool>('start') ?? false; } catch (_) { return false; }
  }
  static Future<void> stop() async {
    if (!_ok) return;
    try { await _ch.invokeMethod('stop'); } catch (_) {}
  }
  static Future<bool> isRunning() async {
    if (!_ok) return false;
    try { return await _ch.invokeMethod<bool>('isRunning') ?? false; } catch (_) { return false; }
  }
  /// App 在后台时收到对方消息/报备, 弹系统通知
  static Future<void> showMessage(String title, String body) async {
    if (!_ok) return;
    try { await _ch.invokeMethod('showMessage', {'title': title, 'body': body}); } catch (_) {}
  }
}
