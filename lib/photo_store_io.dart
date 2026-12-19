// 移动端：相册原图存 App 文档目录 album/，元数据 album.json
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<Directory> _albumDir() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/album');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

String _safe(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

Future<void> savePhotoBytes(String id, Uint8List bytes) async {
  final dir = await _albumDir();
  await File('${dir.path}/${_safe(id)}.jpg').writeAsBytes(bytes, flush: true);
}

Future<Uint8List?> readPhotoBytes(String id) async {
  try {
    final dir = await _albumDir();
    final f = File('${dir.path}/${_safe(id)}.jpg');
    if (!await f.exists()) return null;
    return await f.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> deletePhotoBytes(String id) async {
  try {
    final dir = await _albumDir();
    final f = File('${dir.path}/${_safe(id)}.jpg');
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

Future<void> saveAlbumMeta(String json) async {
  final dir = await _albumDir();
  await File('${dir.path}/album.json').writeAsString(json, flush: true);
}

Future<String?> readAlbumMeta() async {
  try {
    final dir = await _albumDir();
    final f = File('${dir.path}/album.json');
    if (!await f.exists()) return null;
    return await f.readAsString();
  } catch (_) {
    return null;
  }
}

Future<void> saveAlbumMetaScoped(String scope, String json) async {
  final dir = await _albumDir();
  await File('${dir.path}/album-${_safe(scope)}.json')
      .writeAsString(json, flush: true);
}

Future<String?> readAlbumMetaScoped(String scope) async {
  try {
    final dir = await _albumDir();
    final f = File('${dir.path}/album-${_safe(scope)}.json');
    if (!await f.exists()) return null;
    return await f.readAsString();
  } catch (_) {
    return null;
  }
}
