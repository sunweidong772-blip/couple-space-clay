// QQ 登录桥 (非 Android 平台占位: 网页版不提供 QQ 登录)
class QqAuthResult {
  const QqAuthResult({this.openid = '', this.accessToken = '', this.error = ''});
  final String openid;
  final String accessToken;
  final String error;
  bool get ok => openid.isNotEmpty && accessToken.isNotEmpty;
}

Future<bool> qqInstalled() async => false;

Future<QqAuthResult> qqAuthorize() async =>
    const QqAuthResult(error: '当前平台不支持 QQ 登录，请用邮箱登录');
