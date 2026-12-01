import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// Refresh token di secure storage; access token hanya di memori.
/// Pasangan token disimpan dan dihapus sebagai satu unit.
class TokenStore {
  TokenStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  static const _kRefresh = 'refresh_token';
  static const _kExpires = 'refresh_expires_at';

  final FlutterSecureStorage _storage;
  String? _access;

  String? get accessToken => _access;

  Future<void> save(Tokens t) async {
    _access = t.accessToken;
    await Future.wait([
      _storage.write(key: _kRefresh, value: t.refreshToken),
      _storage.write(
        key: _kExpires,
        value: t.refreshExpiresAt.toUtc().toIso8601String(),
      ),
    ]);
  }

  /// Null bila tidak ada atau sudah melewati batas sesi.
  Future<String?> refreshToken() async {
    final token = await _storage.read(key: _kRefresh);
    if (token == null) return null;
    final exp = DateTime.tryParse(await _storage.read(key: _kExpires) ?? '');
    if (exp != null && exp.isBefore(DateTime.now())) {
      await clear();
      return null;
    }
    return token;
  }

  Future<void> clear() async {
    _access = null;
    await Future.wait([
      _storage.delete(key: _kRefresh),
      _storage.delete(key: _kExpires),
    ]);
  }
}
