import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// 桌面 / 移动端：支持通过 HTTP 代理访问模型接口。
http.Client createHttpClient(String proxy) {
  final p = proxy.trim();
  if (p.isEmpty) return http.Client();
  final io = HttpClient();
  io.findProxy = (uri) => 'PROXY $p';
  io.connectionTimeout = const Duration(seconds: 20);
  return IOClient(io);
}

bool isNetworkException(Object e) =>
    e is SocketException ||
    e is HandshakeException ||
    e is HttpException ||
    e is http.ClientException;
