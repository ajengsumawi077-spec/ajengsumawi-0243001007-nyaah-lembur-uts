import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';

import '../config.dart';
import 'api_client.dart';
import 'models.dart';
import 'token_store.dart';

enum AuthStatus { restoring, signedOut, signedIn, restoreFailed }

/// Versi untuk google_sign_in 6.x (cocok dengan Flutter 3.27 / Dart 3.6).
class AuthController extends ChangeNotifier {
  AuthController({TokenStore? tokenStore})
      : tokens = tokenStore ?? TokenStore() {
    api = ApiClient(tokenStore: tokens);
  }

  final TokenStore tokens;
  late final ApiClient api;

  // serverClientId = Web Client ID agar Google menerbitkan ID token
  // untuk backend dosen.
  final GoogleSignIn _google = GoogleSignIn(
    scopes: const ['email', 'profile'],
    serverClientId: googleWebClientId,
  );

  AuthStatus status = AuthStatus.restoring;
  AppUser? user;
  bool busy = false;

  /// Pesan untuk ditampilkan di UI (null bila tidak ada).
  String? message;

  void _set(AuthStatus s, {AppUser? u, String? msg}) {
    status = s;
    user = u;
    message = msg;
    notifyListeners();
  }

  /// "Aktivasi login": dipanggil saat app dibuka. Bila ada refresh token,
  /// tukar langsung lalu ambil profil, jadi user tidak perlu login ulang.
  Future<void> restore() async {
    _set(AuthStatus.restoring);
    if (await tokens.refreshToken() == null) {
      _set(AuthStatus.signedOut);
      return;
    }
    try {
      await api.refreshOnce();
      _set(AuthStatus.signedIn, u: await api.me());
    } on ApiException catch (e) {
      _handleSessionError(e);
    }
  }

  void _handleSessionError(ApiException e) {
    if (e.isTransient) {
      _set(AuthStatus.restoreFailed, msg: _text(e));
    } else if (e.code == 'ACCOUNT_DISABLED') {
      _set(AuthStatus.signedOut, msg: 'Akun ini tidak dapat digunakan.');
    } else {
      tokens.clear();
      _set(AuthStatus.signedOut, msg: 'Sesi berakhir. Silakan login kembali.');
    }
  }

  /// Login Google -> ID token -> POST /auth/google -> simpan token.
  Future<void> signInWithGoogle() async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      // Clear the previously selected Google identity so a fresh login
      // always asks the user to choose an account again.
      await _google.signOut();
      final account = await _google.signIn();
      if (account == null) {
        message = 'Login dibatalkan.';
        return;
      }
      final auth = await account.authentication;
      await _exchange(auth.idToken);
    } on PlatformException catch (e) {
      debugPrint('Google sign-in error: ${e.code} ${e.message}');
      final text = '${e.message}';
      if (text.contains('ApiException: 10') || text.contains('10:')) {
        message = 'Konfigurasi OAuth Android belum cocok. Periksa package '
            'name dan SHA-1 yang didaftarkan di Google Cloud.\n($text)';
      } else if (e.code == 'sign_in_canceled') {
        message = 'Login dibatalkan.';
      } else {
        message = 'Login Google gagal (${e.code}): $text';
      }
    } catch (e, st) {
      _handleLoginError(e, st);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _exchange(String? idToken) async {
    if (idToken == null) {
      throw StateError('ID token kosong: periksa serverClientId');
    }
    final res = await api.loginWithGoogle(
      idToken: idToken,
      deviceName: 'Flutter ${defaultTargetPlatform.name}',
    );
    await tokens.save(res.tokens);
    _set(AuthStatus.signedIn, u: res.user);
  }

  void _handleLoginError(Object e, StackTrace st) {
    debugPrint('Login error: $e\n$st');
    if (e is ApiException) {
      message = _text(e);
    } else if (e is StateError) {
      message = e.message;
    } else {
      message = 'Login gagal: $e';
    }
  }

  Future<void> logout() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    String? msg;
    try {
      final refresh = await tokens.refreshToken();
      if (refresh != null) await api.logout(refresh);
    } catch (e, st) {
      debugPrint('Logout server error: $e\n$st');
      msg = 'Keluar dari perangkat ini. Server tidak terjangkau, '
          'sesi di server belum terkonfirmasi dicabut.';
    }
    try {
      await tokens.clear();
    } catch (e, st) {
      debugPrint('Logout clear error: $e\n$st');
    }
    try {
      await _google.signOut();
    } catch (e, st) {
      debugPrint('Google signOut error: $e\n$st');
    }
    busy = false;
    _set(AuthStatus.signedOut, msg: msg);
  }

  String _text(ApiException e) {
    final rid = e.requestId == null ? '' : '\n(ID: ${e.requestId})';
    switch (e.code) {
      case ApiException.network:
        return 'Tidak dapat terhubung ke server. Periksa koneksi lalu coba lagi.';
      case 'GOOGLE_TOKEN_INVALID':
        return 'Login Google tidak dapat diverifikasi. Silakan coba lagi.';
      case 'ACCOUNT_DISABLED':
        return 'Akun ini tidak dapat digunakan.';
      case 'RATE_LIMITED':
        return 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.';
      case 'AUTH_PROVIDER_UNAVAILABLE':
      case 'SERVICE_UNAVAILABLE':
        return 'Layanan sedang sibuk. Coba lagi nanti.';
      default:
        return 'Terjadi kesalahan (${e.code}).$rid';
    }
  }
}
