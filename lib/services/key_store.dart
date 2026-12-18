import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// API Key 存储抽象：正式环境走系统安全存储，测试用内存实现。
abstract class KeyStore {
  Future<String?> read(String providerId);
  Future<void> write(String providerId, String value);
  Future<void> delete(String providerId);
}

class SecureKeyStore implements KeyStore {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  String _key(String providerId) => 'xcx_api_key_$providerId';

  @override
  Future<String?> read(String providerId) =>
      _storage.read(key: _key(providerId));

  @override
  Future<void> write(String providerId, String value) =>
      _storage.write(key: _key(providerId), value: value);

  @override
  Future<void> delete(String providerId) =>
      _storage.delete(key: _key(providerId));
}

class MemoryKeyStore implements KeyStore {
  final Map<String, String> _keys = {};

  @override
  Future<String?> read(String providerId) async => _keys[providerId];

  @override
  Future<void> write(String providerId, String value) async {
    _keys[providerId] = value;
  }

  @override
  Future<void> delete(String providerId) async {
    _keys.remove(providerId);
  }
}
