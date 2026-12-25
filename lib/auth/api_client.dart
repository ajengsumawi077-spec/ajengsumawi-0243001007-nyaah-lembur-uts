import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config.dart';
import 'models.dart';
import 'token_store.dart';

/// Klien HTTP untuk Auth Service dan Business API (kontrak v1).
class ApiClient {
  ApiClient({
    required this.tokenStore,
    http.Client? client,
    String? baseUrl,
    String? businessBaseUrl,
  })  : _http = client ?? http.Client(),
        _base = baseUrl ?? apiBaseUrl,
        _businessBase = (businessBaseUrl ?? businessApiBaseUrl)
            .replaceFirst(RegExp(r'/+$'), '');

  final TokenStore tokenStore;
  final http.Client _http;
  final String _base;
  final String _businessBase;

  static const _timeout = Duration(seconds: 20);

  Future<void>? _refreshing;

  // ---- Endpoint publik ----

  Future<({AppUser user, Tokens tokens, bool isNewUser})> loginWithGoogle({
    required String idToken,
    String? deviceName,
  }) async {
    final data = await _send('POST', '/auth/google', body: {
      'id_token': idToken,
      if (deviceName != null && deviceName.isNotEmpty)
        'device_name': deviceName,
    });
    return (
      user: AppUser.fromJson(data!['user'] as Map<String, dynamic>),
      tokens: Tokens.fromJson(data['tokens'] as Map<String, dynamic>),
      isNewUser: data['is_new_user'] as bool? ?? false,
    );
  }

  Future<AppUser> me() async {
    final data = await authed(
      (access) => _send('GET', '/auth/me', accessToken: access),
    );
    return AppUser.fromJson(data!['user'] as Map<String, dynamic>);
  }

  /// Daftar kategori publik dari Business API.
  Future<List<Map<String, dynamic>>> businessCategories() async {
    _requireBusinessBase();
    final data = await _send('GET', '/categories', baseUrl: _businessBase);
    return _items(data);
  }

  /// Daftar paket publik dari Business API.
  Future<List<Map<String, dynamic>>> businessPackages({
    int page = 1,
    int limit = 50,
  }) async {
    _requireBusinessBase();
    final data = await _send(
      'GET',
      '/packages?page=$page&limit=$limit',
      baseUrl: _businessBase,
    );
    return _items(data);
  }

  /// Detail paket diperlukan untuk membaca model harga dan jenis peserta.
  Future<Map<String, dynamic>> businessPackageDetail(String packageId) async {
    _requireBusinessBase();
    final data = await _send(
      'GET',
      '/packages/$packageId',
      baseUrl: _businessBase,
    );
    return data!;
  }

  /// Instruksi transfer bank untuk pesanan milik pengguna.
  Future<Map<String, dynamic>> businessPaymentInstructions(String bookingId) async {
    _requireBusinessBase();
    final data = await authed((access) => _send(
          'GET',
          '/bookings/$bookingId/payment',
          baseUrl: _businessBase,
          accessToken: access,
        ));
    return data!;
  }

  /// Tiket hanya tersedia setelah pembayaran disetujui pengelola.
  Future<Map<String, dynamic>> businessTicket(String bookingId) async {
    _requireBusinessBase();
    final data = await authed((access) => _send(
          'GET',
          '/bookings/$bookingId/ticket',
          baseUrl: _businessBase,
          accessToken: access,
        ));
    return data!;
  }

  /// Unggah bukti transfer. Server akan mengubah status pesanan ke diproses.
  Future<Map<String, dynamic>> uploadBusinessPaymentProof({
    required String bookingId,
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    required String idempotencyKey,
  }) async {
    _requireBusinessBase();
    final data = await authed((access) => _uploadPaymentProof(
          bookingId: bookingId,
          bytes: bytes,
          filename: filename,
          mimeType: mimeType,
          accessToken: access,
          idempotencyKey: idempotencyKey,
        ));
    return data!;
  }

  Future<Map<String, dynamic>?> _uploadPaymentProof({
    required String bookingId,
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    required String idempotencyKey,
    String? accessToken,
  }) async {
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$_businessBase/bookings/$bookingId/payment-proof'),
    )
      ..headers['Accept'] = 'application/json'
      ..headers['Idempotency-Key'] = idempotencyKey;
    if (accessToken != null) req.headers['Authorization'] = 'Bearer $accessToken';
    final parts = mimeType.split('/');
    req.files.add(http.MultipartFile.fromBytes(
      'bukti',
      bytes,
      filename: filename,
      contentType: parts.length == 2 ? MediaType(parts[0], parts[1]) : null,
    ));

    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(_timeout))
          .timeout(_timeout);
    } on Object {
      throw const ApiException(
        code: ApiException.network,
        message: 'Bukti pembayaran tidak dapat dikirim ke server.',
      );
    }
    Map<String, dynamic>? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } on Object {
      json = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final data = json?['data'];
      if (data is Map<String, dynamic>) return data;
      throw ApiException(
        code: 'BAD_RESPONSE',
        message: 'Respons unggah bukti tidak dikenali.',
        status: res.statusCode,
      );
    }
    final err = json?['error'];
    throw ApiException(
      code: err is Map ? (err['code'] as String? ?? 'UNKNOWN') : 'UNKNOWN',
      message: err is Map
          ? (err['message'] as String? ?? 'Bukti pembayaran ditolak.')
          : 'Bukti pembayaran ditolak.',
      status: res.statusCode,
      requestId: json?['request_id'] as String?,
    );
  }

  /// Beranda personal; memerlukan access token dari Auth Service.
  Future<Map<String, dynamic>> businessHome() async {
    _requireBusinessBase();
    final data = await authed((access) => _send(
          'GET',
          '/home',
          baseUrl: _businessBase,
          accessToken: access,
        ));
    return data!;
  }

  /// Profil Business API; berbeda dari profil milik Auth Service.
  Future<Map<String, dynamic>> businessProfile() async {
    _requireBusinessBase();
    final data = await authed((access) => _send(
          'GET',
          '/users/me',
          baseUrl: _businessBase,
          accessToken: access,
        ));
    return data!;
  }

  /// Simpan profil ke Business API. Token tetap berasal dari Auth Service.
  Future<Map<String, dynamic>> updateBusinessProfile({
    required String fullName,
    required String whatsapp,
  }) async {
    _requireBusinessBase();
    final data = await authed((access) => _send(
          'PUT',
          '/users/me',
          baseUrl: _businessBase,
          body: {'nama_lengkap': fullName, 'no_whatsapp': whatsapp},
          accessToken: access,
        ));
    return data!;
  }

  /// Membuat pesanan wisata pada Business API.
  Future<Map<String, dynamic>> createBusinessBooking({
    required String packageId,
    required String visitDate,
    required List<Map<String, dynamic>> participants,
    required String fullName,
    required String whatsapp,
    String? note,
    required String idempotencyKey,
  }) async {
    _requireBusinessBase();
    final data = await authed((access) => _send(
          'POST',
          '/bookings',
          baseUrl: _businessBase,
          accessToken: access,
          idempotencyKey: idempotencyKey,
          body: {
            'package_id': packageId,
            'tanggal_kunjungan': visitDate,
            'peserta': participants,
            'nama_pemesan': fullName,
            'no_whatsapp': whatsapp,
            if (note != null && note.trim().isNotEmpty) 'catatan': note.trim(),
          },
        ));
    return data!;
  }

  /// Membaca pesanan wisata milik pengguna dari Business API.
  Future<List<Map<String, dynamic>>> businessBookings({
    int page = 1,
    int limit = 20,
  }) async {
    _requireBusinessBase();
    final list = await authed((access) => _send(
          'GET',
          '/bookings?tab=semua&page=$page&limit=$limit',
          baseUrl: _businessBase,
          accessToken: access,
        ));
    final summaries = _items(list);
    return Future.wait(summaries.map((summary) async {
      final id = summary['id'];
      if (id is! String || id.isEmpty) return summary;
      try {
        final detail = await authed((access) => _send(
              'GET',
              '/bookings/$id',
              baseUrl: _businessBase,
              accessToken: access,
            ));
        return detail ?? summary;
      } on ApiException {
        return summary;
      }
    }));
  }

  void _requireBusinessBase() {
    if (_businessBase.trim().isEmpty) {
      throw const ApiException(
        code: 'BUSINESS_API_NOT_CONFIGURED',
        message: 'Alamat backend belum dikonfigurasi.',
      );
    }
  }

  List<Map<String, dynamic>> _items(Map<String, dynamic>? data) {
    final items = data?['items'];
    if (items is! List) return const [];
    return items
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> logout(String refreshToken) async {
    await _send('POST', '/auth/logout', body: {'refresh_token': refreshToken});
  }

  // ---- Request terautentikasi + refresh single-flight ----

  Future<Map<String, dynamic>?> authed(
    Future<Map<String, dynamic>?> Function(String? accessToken) send,
  ) async {
    // Access token hilang dari memori (app baru dibuka): refresh dulu.
    if (tokenStore.accessToken == null) await refreshOnce();
    try {
      return await send(tokenStore.accessToken);
    } on ApiException catch (e) {
      if (e.status == 401 && e.code == 'ACCESS_TOKEN_EXPIRED') {
        await refreshOnce(); // semua request paralel menunggu Future yang sama
        return send(tokenStore.accessToken); // ulang tepat satu kali
      }
      rethrow;
    }
  }

  Future<void> refreshOnce() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _doRefresh() async {
    final refresh = await tokenStore.refreshToken();
    if (refresh == null) {
      throw const ApiException(
        code: 'REFRESH_TOKEN_INVALID',
        message: 'Sesi tidak ditemukan.',
      );
    }
    try {
      final data = await _send('POST', '/auth/refresh',
          body: {'refresh_token': refresh});
      await tokenStore
          .save(Tokens.fromJson(data!['tokens'] as Map<String, dynamic>));
    } on ApiException catch (e) {
      // Sesi tidak bisa dipakai lagi. Jaringan/503: token dipertahankan.
      if (e.code == 'REFRESH_TOKEN_INVALID' || e.code == 'ACCOUNT_DISABLED') {
        await tokenStore.clear();
      }
      rethrow;
    }
  }

  // ---- Transport ----

  Future<Map<String, dynamic>?> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? accessToken,
    String? baseUrl,
    String? idempotencyKey,
  }) async {
    final req = http.Request(method, Uri.parse('${baseUrl ?? _base}$path'))
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    if (accessToken != null) {
      req.headers['Authorization'] = 'Bearer $accessToken';
    }
    if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
      req.headers['Idempotency-Key'] = idempotencyKey;
    }

    http.Response res;
    try {
      res = await http.Response.fromStream(
        await _http.send(req).timeout(_timeout),
      ).timeout(_timeout);
    } on Object {
      throw const ApiException(
        code: ApiException.network,
        message: 'Tidak dapat terhubung ke server.',
      );
    }

    if (res.statusCode == 204) return null;

    Map<String, dynamic>? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } on Object {
      json = null;
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      final data = json?['data'];
      if (data is Map<String, dynamic>) return data;
      if (data is List) {
        return {
          'items': data,
          if (json?['meta'] is Map<String, dynamic>) 'meta': json!['meta'],
        };
      }
      throw ApiException(
        code: 'BAD_RESPONSE',
        message: 'Respons server tidak dikenali.',
        status: res.statusCode,
      );
    }

    final err = json?['error'];
    throw ApiException(
      code: err is Map ? (err['code'] as String? ?? 'UNKNOWN') : 'UNKNOWN',
      message: err is Map
          ? (err['message'] as String? ?? 'Terjadi kesalahan.')
          : 'Terjadi kesalahan.',
      status: res.statusCode,
      requestId: json?['request_id'] as String?,
    );
  }
}
