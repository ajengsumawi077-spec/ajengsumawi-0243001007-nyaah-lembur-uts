/// Base URL Auth Service dosen (Google login, refresh, logout).
/// Override untuk dev:
/// flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://googleservice.nxt.my.id/api/v1',
);

/// Base URL Business API dosen (profil, paket, pemesanan).
/// Isi dengan host backend yang benar saat build, contoh:
/// --dart-define=BUSINESS_API_BASE_URL=https://api.example.com/api/v1
const businessApiBaseUrl = String.fromEnvironment(
  'BUSINESS_API_BASE_URL',
  defaultValue: 'https://nyaahlembur.nxt.my.id/api/v1',
);

/// Web Client ID (sama dengan GOOGLE_WEB_CLIENT_ID di backend), dipakai
/// sebagai serverClientId agar Google menerbitkan ID token untuk backend.
/// Ini ID publik, bukan secret.
const googleWebClientId = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
  defaultValue:
      '719232078562-i0boknpj6iqfnni8q2e9gsum4cfc2t0b.apps.googleusercontent.com',
);
