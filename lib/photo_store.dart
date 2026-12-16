// 相册原图与元数据本地存储（条件导入：移动端落文件，Web 内存兜底）
export 'photo_store_stub.dart'
    if (dart.library.io) 'photo_store_io.dart';
