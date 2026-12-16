// 更新包 APK 本地保存（条件导入：移动端落文件，Web 返回 null 走浏览器直下）
export 'download_store_stub.dart'
    if (dart.library.io) 'download_store_io.dart';
