class AppUser {
  const AppUser({
    required this.id,
    required this.emailVerified,
    this.email,
    this.name,
    this.pictureUrl,
  });

  final String id;
  final String? email;
  final bool emailVerified;
  final String? name;
  final String? pictureUrl;

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] as String,
        email: j['email'] as String?,
        emailVerified: j['email_verified'] as bool? ?? false,
        name: j['name'] as String?,
        pictureUrl: j['picture_url'] as String?,
      );
}

class Tokens {
  const Tokens({
    required this.accessToken,
    required this.refreshToken,
    required this.refreshExpiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime refreshExpiresAt;

  factory Tokens.fromJson(Map<String, dynamic> j) => Tokens(
        accessToken: j['access_token'] as String,
        refreshToken: j['refresh_token'] as String,
        refreshExpiresAt: DateTime.parse(j['refresh_expires_at'] as String),
      );
}

/// Error dari backend atau jaringan. Logika memakai [code], bukan [message].
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.status,
    this.requestId,
  });

  final String code;
  final String message;
  final int? status;
  final String? requestId;

  static const network = 'NETWORK_ERROR';

  bool get isNetwork => code == network;
  bool get isTransient =>
      isNetwork ||
      code == 'SERVICE_UNAVAILABLE' ||
      code == 'AUTH_PROVIDER_UNAVAILABLE';

  @override
  String toString() => 'ApiException($code, $status, $message, $requestId)';
}
