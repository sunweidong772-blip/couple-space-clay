// Web/不支持文件系统平台：原图与相册元数据只存内存（刷新即失，缩略图仍在）
import 'dart:typed_data';

final Map<String, Uint8List> _photos = {};
String? _meta;

Future<void> savePhotoBytes(String id, Uint8List bytes) async {
  _photos[id] = bytes;
}

Future<Uint8List?> readPhotoBytes(String id) async => _photos[id];

Future<void> deletePhotoBytes(String id) async {
  _photos.remove(id);
}

Future<void> saveAlbumMeta(String json) async {
  _meta = json;
}

Future<String?> readAlbumMeta() async => _meta;
