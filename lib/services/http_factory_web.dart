import 'package:http/http.dart' as http;

/// Web 端：浏览器直连（代理由浏览器/系统设置决定）。
http.Client createHttpClient(String proxy) => http.Client();

bool isNetworkException(Object e) => e is http.ClientException;
