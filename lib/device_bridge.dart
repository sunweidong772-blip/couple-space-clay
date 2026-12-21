// 原生设备桥: 手机状态/App使用统计/通话记录/锁屏/截屏/语音播报/锁屏卡
// 全部经 MethodChannel 调 android-src/DeviceBridge.kt, 非安卓/未授权静默降级。
import 'package:flutter/services.dart';

class DeviceBridge {
  static const _ch = MethodChannel('com.xiaofangkuai.couple_space/device');

  static Future<Map<String, dynamic>> state() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('getState');
      return r ?? {};
    } catch (_) {
      return {};
    }
  }

  static Future<bool> openUsageAccess() async {
    try {
      return await _ch.invokeMethod<bool>('openUsageAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> usageStats(int dayOffset) async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>(
          'getUsageStats', {'dayOffset': dayOffset});
      return r ?? {};
    } catch (_) {
      return {};
    }
  }

  /// 向系统动态查询应用真实名(MAIN/LAUNCHER queries + PackageManager), 查不到返回「其他应用」
  static Future<Map<String, String>> appLabels(List<String> pkgs) async {
    try {
      final r = await _ch.invokeMapMethod<String, String>(
          'appLabels', {'pkgs': pkgs});
      return r ?? {};
    } catch (_) {
      return {};
    }
  }

  static Future<bool> requestCallLog() async {
    try {
      return await _ch.invokeMethod<bool>('requestCallLogPermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> callLogs() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('getCallLogs');
      final calls = r?['calls'];
      if (calls is List) {
        return calls
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<bool> requestDeviceAdmin() async {
    try {
      return await _ch.invokeMethod<bool>('requestDeviceAdmin') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> lockNow() async {
    try {
      return await _ch.invokeMethod<bool>('lockNow') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> speak(String text) async {
    try {
      return await _ch.invokeMethod<bool>('speak', {'text': text}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> startRecord() async {
    try {
      return await _ch.invokeMethod<bool>('startRecord') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 返回 {data: base64 m4a, durMs: int}，失败 null
  static Future<Map<String, dynamic>?> stopRecord() async {
    try {
      return await _ch.invokeMapMethod<String, dynamic>('stopRecord');
    } catch (_) {
      return null;
    }
  }

  static Future<void> cancelRecord() async {
    try {
      await _ch.invokeMethod('cancelRecord');
    } catch (_) {}
  }

  /// 自动播放录音，播放完才返回 true
  static Future<bool> playAudio(String b64) async {
    try {
      return await _ch
              .invokeMethod<bool>('playAudio', {'data': b64})
              .timeout(const Duration(seconds: 90), onTimeout: () => false) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestScreenCapture() async {
    try {
      return await _ch.invokeMethod<bool>('requestScreenCapture') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> captureScreen() async {
    try {
      return await _ch.invokeMethod<String>('captureScreen');
    } catch (_) {
      return null;
    }
  }

  static Future<void> updateLockCard(String title, String body) async {
    try {
      await _ch.invokeMethod('updateLockCard',
          {'title': title, 'body': body});
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> drainEvents() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('drainEvents');
      final ev = r?['events'];
      if (ev is List) {
        return ev
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }
}
