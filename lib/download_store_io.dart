import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<String?> saveApkBytes(Uint8List bytes) async {
  final dir = await getApplicationDocumentsDirectory();
  final file = File('${dir.path}/aimely-update.apk');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
