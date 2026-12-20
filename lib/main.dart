import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'auth/auth_controller.dart';
import 'auth/models.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _auth = AuthController();

  @override
  void initState() {
    super.initState();
    _auth.restore();
  }

  @override
  void dispose() {
    _auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFD3DC27);
    return MaterialApp(
      title: 'Nyaah Lembur',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: accent),
        scaffoldBackgroundColor: Colors.white,
        useMaterial3: true,
      ),
      home: NyaahLemburPage(auth: _auth),
    );
  }
}

class NyaahLemburPage extends StatefulWidget {
  const NyaahLemburPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<NyaahLemburPage> createState() => _NyaahLemburPageState();
}

class _NyaahLemburPageState extends State<NyaahLemburPage> {
  late final WebViewController _controller;
  bool _isLoading = true;
  String? _errorMessage;

  static const _hookScript = r'''(function () {
  window.__nativeHookInstalled = true;
  window.__googlePending = false;
  window.__googleLoginApproved = false;

  function findGoogleButton(target) {
    var el = target;
    for (var i = 0; i < 14 && el && el !== document.body; i++) {
      if (el.getAttribute && el.getAttribute('data-action') === 'google-login') {
        return el;
      }
      if (el.classList && el.classList.contains('google-button')) {
        return el;
      }
      var txt = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
      if (/masuk menggunakan google/i.test(txt) && txt.length < 80) {
        return el;
      }
      el = el.parentElement;
    }
    return null;
  }

  function triggerGoogleAuth(e) {
    var btn = findGoogleButton(e.target);
    if (!btn) return;

    e.preventDefault();
    e.stopPropagation();
    if (typeof e.stopImmediatePropagation === 'function') {
      e.stopImmediatePropagation();
    }

    if (!window.__googlePending) {
      window.__googlePending = true;
      window.__googleLoginApproved = false;
      try {
        if (window.NativeAuth && typeof window.NativeAuth.postMessage === 'function') {
          window.NativeAuth.postMessage('google_login');
        } else if (typeof NativeAuth !== 'undefined') {
          NativeAuth.postMessage('google_login');
        } else {
          window.__googlePending = false;
        }
      } catch (err) {
        window.__googlePending = false;
      }
    }
  }

  function triggerNativeLogout(e) {
    var el = e.target;
    for (var i = 0; i < 14 && el && el !== document.body; i++) {
      if (el.getAttribute && el.getAttribute('data-action') === 'logout') {
        try {
          if (window.NativeAuth && typeof window.NativeAuth.postMessage === 'function') {
            window.NativeAuth.postMessage('logout');
          }
        } catch (err) {}
        return;
      }
      el = el.parentElement;
    }
  }

  document.addEventListener('click', triggerGoogleAuth, true);
  document.addEventListener('click', triggerNativeLogout, true);

  if (typeof render === 'function' && !window.__renderWrapped) {
    window.__renderWrapped = true;
    var origRender = render;
    render = function () {
      if (
        typeof state !== 'undefined' &&
        state.screen === 'google-success' &&
        !window.__googleLoginApproved
      ) {
        state.screen = 'auth';
      }
      return origRender.apply(this, arguments);
    };
  }

  window.__nativeLoginSuccess = function (name, email) {
    window.__googlePending = false;
    window.__googleLoginApproved = true;
    try {
      if (typeof state !== 'undefined') {
        if (name) {
          state.userName = name;
          state.name = name;
        }
        if (email) {
          state.email = email;
        }
        state.screen = 'google-success';
      }
      if (typeof render === 'function') {
        render();
      }
      try {
        if (window.NativeAuth && typeof window.NativeAuth.postMessage === 'function') {
          window.NativeAuth.postMessage(JSON.stringify({ action: 'load_user_data' }));
        }
      } catch (err) {}
    } catch (err) {
      console.error('nativeLoginSuccess error:', err);
    }
  };

  window.__nativeLoginCancel = function () {
    window.__googlePending = false;
    window.__googleLoginApproved = false;
    try {
      if (typeof state !== 'undefined' && state.screen === 'google-success') {
        state.screen = 'auth';
        if (typeof render === 'function') render();
      }
    } catch (err) {}
  };
})();''';

  @override
  void initState() {
    super.initState();
    _initController();
  }

  void _initController() {
    try {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..addJavaScriptChannel(
          'NativeAuth',
          onMessageReceived: (msg) {
            if (msg.message == 'google_login') {
              _loginWithGoogle();
            } else if (msg.message == 'logout') {
              widget.auth.logout();
            } else {
              _handleNativeMessage(msg.message);
            }
          },
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
              _controller.runJavaScript(_hookScript).then((_) {
                _loadBusinessCatalog();
              });
              if (mounted) setState(() => _isLoading = false);
            },
            onWebResourceError: (error) {
              if (error.isForMainFrame ?? true) {
                setState(() {
                  _errorMessage = 'Gagal memuat halaman: ${error.description}';
                  _isLoading = false;
                });
              }
            },
          ),
        );
      _controller.loadFlutterAsset('nyaah-lembur.html');
    } catch (e) {
      setState(() {
        _errorMessage = 'Inisialisasi WebView gagal: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadBusinessCatalog() async {
    try {
      final categories = await widget.auth.api.businessCategories();
      final packages = await widget.auth.api.businessPackages();
      await _controller.runJavaScript(
        'window.__nativeCatalogLoaded && window.__nativeCatalogLoaded('
        'true, ${jsonEncode(categories)}, ${jsonEncode(packages)}, null);',
      );
    } on ApiException catch (e) {
      await _controller.runJavaScript(
        'window.__nativeCatalogLoaded && window.__nativeCatalogLoaded('
        'false, [], [], ${jsonEncode(e.message)});',
      );
    } catch (_) {
      await _controller.runJavaScript(
        'window.__nativeCatalogLoaded && window.__nativeCatalogLoaded('
        'false, [], [], ${jsonEncode('Tidak dapat memuat kategori dan paket.')});',
      );
    }
  }

  Future<void> _loadBusinessUserData() async {
    if (widget.auth.status != AuthStatus.signedIn) return;
    try {
      final profile = await widget.auth.api.businessProfile();
      final home = await widget.auth.api.businessHome();
      await _controller.runJavaScript(
        'window.__nativeUserDataLoaded && window.__nativeUserDataLoaded('
        '${jsonEncode(profile)}, ${jsonEncode(home)}, null);',
      );
    } on ApiException catch (e) {
      await _controller.runJavaScript(
        'window.__nativeUserDataLoaded && window.__nativeUserDataLoaded('
        'null, null, ${jsonEncode(e.message)});',
      );
    } catch (_) {
      await _controller.runJavaScript(
        'window.__nativeUserDataLoaded && window.__nativeUserDataLoaded('
        'null, null, ${jsonEncode('Tidak dapat memuat profil dari server.')});',
      );
    }
  }

  Future<void> _handleNativeMessage(String message) async {
    Map<String, dynamic> payload;
    try {
      payload = jsonDecode(message) as Map<String, dynamic>;
    } on Object {
      return;
    }
    switch (payload['action']) {
      case 'load_catalog':
        await _loadBusinessCatalog();
        return;
      case 'load_package_detail':
        await _loadBusinessPackageDetail(payload);
        return;
      case 'load_user_data':
        await _loadBusinessUserData();
        return;
      case 'load_bookings':
        await _loadBusinessBookings();
        return;
      case 'create_booking':
        await _createBusinessBooking(payload);
        return;
      case 'save_profile':
        break;
      default:
        return;
    }

    var success = false;
    var responseMessage = 'Profil gagal disimpan. Coba lagi.';
    Map<String, dynamic>? profile;
    Map<String, dynamic>? home;
    try {
      final name = (payload['name'] as String? ?? '').trim();
      final phone = (payload['phone'] as String? ?? '').trim();
      if (name.length < 2 || phone.isEmpty) {
        throw const ApiException(
          code: 'INVALID_PROFILE',
          message: 'Nama dan nomor WhatsApp wajib diisi.',
        );
      }
      await widget.auth.api.updateBusinessProfile(
        fullName: name,
        whatsapp: phone,
      );
      success = true;
      responseMessage = 'Informasi berhasil disimpan.';
      try {
        profile = await widget.auth.api.businessProfile();
        home = await widget.auth.api.businessHome();
      } on Object catch (e) {
        debugPrint('Profil tersimpan, tetapi pembacaan ulang gagal: $e');
      }
    } on ApiException catch (e) {
      responseMessage = e.code == 'BUSINESS_API_NOT_CONFIGURED'
          ? 'Alamat backend belum diatur. Minta URL API ke dosen.'
          : e.message;
    } catch (_) {
      responseMessage =
          'Profil gagal disimpan. Periksa koneksi lalu coba lagi.';
    }
    if (!mounted) return;
    await _controller.runJavaScript(
      'window.__nativeProfileResult && window.__nativeProfileResult('
      '${jsonEncode(success)}, ${jsonEncode(responseMessage)}, '
      '${jsonEncode(profile)}, ${jsonEncode(home)});',
    );
  }

  Future<void> _loadBusinessBookings() async {
    var success = false;
    var responseMessage = 'Pesanan belum dapat dimuat.';
    List<Map<String, dynamic>> bookings = const [];
    try {
      bookings = await widget.auth.api.businessBookings();
      success = true;
      responseMessage = '';
    } on ApiException catch (e) {
      responseMessage = e.message;
    } catch (_) {
      responseMessage = 'Tidak dapat memuat pesanan dari server.';
    }
    if (!mounted) return;
    await _controller.runJavaScript(
      'window.__nativeBookingsLoaded && window.__nativeBookingsLoaded('
      '${jsonEncode(success)}, ${jsonEncode(bookings)}, '
      '${jsonEncode(responseMessage)});',
    );
  }

  Future<void> _loadBusinessPackageDetail(Map<String, dynamic> payload) async {
    final packageId = payload['package_id'] as String? ?? '';
    if (packageId.isEmpty) return;
    var success = false;
    var responseMessage = 'Detail paket belum dapat dimuat.';
    Map<String, dynamic>? detail;
    try {
      detail = await widget.auth.api.businessPackageDetail(packageId);
      success = true;
      responseMessage = '';
    } on ApiException catch (e) {
      responseMessage = e.message;
    } catch (_) {
      responseMessage = 'Tidak dapat memuat detail paket dari server.';
    }
    if (!mounted) return;
    await _controller.runJavaScript(
      'window.__nativePackageDetailsLoaded && window.__nativePackageDetailsLoaded('
      '${jsonEncode(packageId)}, ${jsonEncode(success)}, '
      '${jsonEncode(detail)}, ${jsonEncode(responseMessage)});',
    );
  }

  Future<void> _createBusinessBooking(Map<String, dynamic> payload) async {
    var success = false;
    var responseMessage = 'Pemesanan gagal. Coba lagi.';
    Map<String, dynamic>? booking;
    try {
      final rawParticipants = payload['participants'];
      if (rawParticipants is! List) {
        throw const ApiException(
          code: 'INVALID_BOOKING',
          message: 'Data jumlah peserta tidak valid.',
        );
      }
      final participants = rawParticipants
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      booking = await widget.auth.api.createBusinessBooking(
        packageId: payload['package_id'] as String? ?? '',
        visitDate: payload['visit_date'] as String? ?? '',
        participants: participants,
        fullName: payload['name'] as String? ?? '',
        whatsapp: payload['phone'] as String? ?? '',
        note: payload['note'] as String?,
        idempotencyKey: payload['idempotency_key'] as String? ?? '',
      );
      success = true;
      responseMessage = 'Pesanan berhasil dicatat di API.';
    } on ApiException catch (e) {
      responseMessage = e.message;
    } catch (_) {
      responseMessage = 'Pesanan gagal dikirim. Periksa koneksi dan data.';
    }
    if (!mounted) return;
    await _controller.runJavaScript(
      'window.__nativeBookingResult && window.__nativeBookingResult('
      '${jsonEncode(success)}, ${jsonEncode(responseMessage)}, '
      '${jsonEncode(booking)});',
    );
  }

  Future<void> _loginWithGoogle() async {
    final auth = widget.auth;
    if (auth.busy) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Membuka login Google...'),
        duration: Duration(seconds: 1),
      ),
    );

    await auth.signInWithGoogle();
    if (!mounted) return;

    final ok = auth.status == AuthStatus.signedIn && auth.message == null;
    if (ok) {
      final name = auth.user?.name ?? '';
      final email = auth.user?.email ?? '';
      final label = name.isNotEmpty ? name : email;

      messenger.showSnackBar(
        SnackBar(content: Text('Berhasil login sebagai $label')),
      );

      final jsName = jsonEncode(name);
      final jsEmail = jsonEncode(email);
      await _controller.runJavaScript(
        'window.__nativeLoginSuccess && window.__nativeLoginSuccess($jsName, $jsEmail);',
      );
    } else {
      await _controller.runJavaScript(
        'window.__nativeLoginCancel && window.__nativeLoginCancel();',
      );
      final errText = auth.message ??
          'Login Google gagal/dibatalkan (status: ${auth.status.name})';
      messenger.showSnackBar(
        SnackBar(content: Text(errText)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            if (_errorMessage != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red, fontSize: 16),
                  ),
                ),
              )
            else
              Positioned.fill(
                child: WebViewWidget(controller: _controller),
              ),
            if (_isLoading && _errorMessage == null)
              const Center(
                child: CircularProgressIndicator(
                  color: Color(0xFFD3DC27),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
