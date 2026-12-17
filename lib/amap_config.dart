import 'dart:math' as math;

// 高德地图配置。
// Android Key 已由工作室在高德开放平台 (lbs.amap.com) 企业认证后创建,
// 绑定包名 com.xiaofangkuai.couple_space + 固定签名 SHA1, 只能在本 App 使用,
// 因此可随包发布 (AndroidManifest meta-data 同步写入, 见 .github/workflows/build.yml)。
// 构建时仍可用 --dart-define=AMAP_ANDROID_KEY=xxx 覆盖。
// Web 服务 Key 未创建: 地图走 Android SDK 真地图, 不再依赖 Web Key。
class AmapConfig {
  static const androidKey = String.fromEnvironment('AMAP_ANDROID_KEY',
      defaultValue: 'a2ef79843d25bb999ccb2ab5c462967c');
  static const webKey =
      String.fromEnvironment('AMAP_WEB_KEY', defaultValue: '');

  static bool get hasAndroidKey => androidKey.isNotEmpty;
  static bool get hasWebKey => webKey.isNotEmpty;

  /// 高德静态地图图片地址 (Web 服务 Key, 仅作兜底保留)。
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

/// 地图上一个标记点。坐标传 WGS-84 (geolocator 原始坐标),
/// 送进高德 SDK 前统一转 GCJ-02, 否则国内会偏几百米。
class AmapMarker {
  final double lat;
  final double lng;
  final String title;

  /// 标记色相 0-360 (高德默认标记): 粉约 330, 蓝约 210, 紫约 260。
  final double hue;
  const AmapMarker(
      {required this.lat,
      required this.lng,
      required this.title,
      this.hue = 330});

  Map<String, dynamic> toChannelMap() {
    final g = wgs84ToGcj02(lat, lng);
    return {'lat': g.$1, 'lng': g.$2, 'title': title, 'hue': hue};
  }
}

/// WGS-84 -> GCJ-02 (国内坐标转换, 标准算法)。境外坐标原样返回。
(double, double) wgs84ToGcj02(double lat, double lng) {
  const a = 6378245.0;
  const ee = 0.00669342162296594323;
  bool outOfChina(double lat, double lng) =>
      lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271;
  if (outOfChina(lat, lng)) return (lat, lng);
  double transformLat(double x, double y) {
    var ret = -100.0 +
        2.0 * x +
        3.0 * y +
        0.2 * y * y +
        0.1 * x * y +
        0.2 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * math.pi) +
            20.0 * math.sin(2.0 * x * math.pi)) *
        2.0 /
        3.0;
    ret += (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) *
        2.0 /
        3.0;
    ret += (160.0 * math.sin(y / 12.0 * math.pi) +
            320 * math.sin(y * math.pi / 30.0)) *
        2.0 /
        3.0;
    return ret;
  }

  double transformLng(double x, double y) {
    var ret = 300.0 +
        x +
        2.0 * y +
        0.1 * x * x +
        0.1 * x * y +
        0.1 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * math.pi) +
            20.0 * math.sin(2.0 * x * math.pi)) *
        2.0 /
        3.0;
    ret += (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) *
        2.0 /
        3.0;
    ret += (150.0 * math.sin(x / 12.0 * math.pi) +
            300.0 * math.sin(x / 30.0 * math.pi)) *
        2.0 /
        3.0;
    return ret;
  }

  var dLat = transformLat(lng - 105.0, lat - 35.0);
  var dLng = transformLng(lng - 105.0, lat - 35.0);
  final radLat = lat / 180.0 * math.pi;
  var magic = math.sin(radLat);
  magic = 1 - ee * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  dLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * math.pi);
  dLng = (dLng * 180.0) / (a / sqrtMagic * math.cos(radLat) * math.pi);
  return (lat + dLat, lng + dLng);
}
