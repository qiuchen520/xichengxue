import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Android / 桌面：写入临时文件后调起系统分享/另存。
Future<String> saveAndShareBytes(String filename, Uint8List bytes,
    {String? mimeType}) async {
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      <XFile>[XFile(file.path, mimeType: mimeType)],
      subject: filename,
    );
    return '已调起分享：$filename';
  } catch (e) {
    return '导出失败：$e';
  }
}
