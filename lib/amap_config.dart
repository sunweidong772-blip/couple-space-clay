// 高德地图配置预留。
// sun 在高德开放平台 (lbs.amap.com) 注册后创建应用:
// 1) Android 平台 Key: 填包名 com.xiaofangkuai.couple_space + 签名 SHA1
// 2) Web 服务 Key: 静态地图/逆地理编码用
// 构建时注入: flutter build apk --dart-define=AMAP_ANDROID_KEY=xxx --dart-define=AMAP_WEB_KEY=yyy
// 未注入时 App 自动用内置示意地图, 不影响定位/轨迹同步。
class AmapConfig {
  static const androidKey =
      String.fromEnvironment('AMAP_ANDROID_KEY', defaultValue: '');
  static const webKey =
      String.fromEnvironment('AMAP_WEB_KEY', defaultValue: '');

  static bool get hasWebKey => webKey.isNotEmpty;

  /// 高德静态地图图片地址 (Web 服务 Key)。坐标为 GCJ-02 近似直接使用。
  static String staticMapUrl({
    required double lat,
    required double lng,
    double? partnerLat,
    double? partnerLng,
    int zoom = 13,
  }) {
    final markers = <String>['mid,0xFF6B9D,$lng,$lat'];
    if (partnerLat != null && partnerLng != null) {
      markers.add('mid,0x7C6BD9,$partnerLng,$partnerLat');
    }
    return 'https://restapi.amap.com/v3/staticmap'
        '?location=$lng,$lat&zoom=$zoom&size=750*750'
        '&markers=${markers.join('|')}&key=$webKey';
  }
}
