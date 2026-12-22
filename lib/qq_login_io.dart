// QQ 登录桥 (Android): 腾讯 QQ SDK (tencent_kit) 拉起 QQ 授权,
// 只把 openid/access_token 交回上层, 由服务端 qq-login 函数验真伪。
// 调用前必须已取得用户对协议的同意 (AccountPage._ensureLegal 先行),
// 这里才 setIsPermissionGranted(true) + registerApp, 不提前初始化 SDK。
import 'dart:async';

import 'package:tencent_kit/tencent_kit.dart';

const qqAppId = '1906777899'; // QQ互联移动应用 Aimely (审核已通过)

class QqAuthResult {
  const QqAuthResult({this.openid = '', this.accessToken = '', this.error = ''});
  final String openid;
  final String accessToken;
  final String error;
  bool get ok => openid.isNotEmpty && accessToken.isNotEmpty;
}

bool _registered = false;

Future<void> _ensureRegistered() async {
  if (_registered) return;
  await TencentKitPlatform.instance.setIsPermissionGranted(granted: true);
  await TencentKitPlatform.instance.registerApp(appId: qqAppId);
  _registered = true;
}

Future<bool> qqInstalled() async {
  try {
    await _ensureRegistered();
    return await TencentKitPlatform.instance.isQQInstalled();
  } catch (_) {
    return false;
  }
}

Future<QqAuthResult> qqAuthorize() async {
  try {
    await _ensureRegistered();
  } catch (_) {
    return const QqAuthResult(error: 'QQ 登录初始化失败，检查网络再试');
  }
  final completer = Completer<QqAuthResult>();
  late final StreamSubscription<TencentResp> sub;
  sub = TencentKitPlatform.instance.respStream().listen((resp) {
    if (resp is! TencentLoginResp || completer.isCompleted) return;
    final openid = resp.openid ?? '';
    final token = resp.accessToken ?? '';
    if (resp.isSuccessful && openid.isNotEmpty && token.isNotEmpty) {
      completer.complete(QqAuthResult(openid: openid, accessToken: token));
    } else {
      completer.complete(const QqAuthResult(error: 'QQ 授权未完成，再试一次'));
    }
  });
  try {
    await TencentKitPlatform.instance.login(
      scope: const <String>[TencentScope.kGetSimpleUserInfo],
    );
    return await completer.future.timeout(
      const Duration(seconds: 120),
      onTimeout: () => const QqAuthResult(error: 'QQ 授权超时，再试一次'),
    );
  } catch (_) {
    return const QqAuthResult(error: '拉起 QQ 失败，确认 QQ 已安装并登录');
  } finally {
    await sub.cancel();
  }
}
