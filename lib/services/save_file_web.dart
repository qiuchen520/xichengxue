import 'dart:html' as html;
import 'dart:typed_data';

/// Web：用浏览器 Blob 触发下载。
Future<String> saveAndShareBytes(String filename, Uint8List bytes,
    {String? mimeType}) async {
  try {
    final blob = html.Blob(<Object>[bytes], mimeType ?? 'application/octet-stream');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
    return '已开始下载：$filename';
  } catch (e) {
    return '导出失败：$e';
  }
}
