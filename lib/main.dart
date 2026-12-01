import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'auth/auth_controller.dart';
import 'screens/login_screen.dart';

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
    // Cek sesi tersimpan: kalau masih valid, langsung masuk tanpa login ulang.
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
      home: ListenableBuilder(
        listenable: _auth,
        builder: (context, _) {
          switch (_auth.status) {
            case AuthStatus.restoring:
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            case AuthStatus.signedIn:
              return NyaahLemburPage(auth: _auth);
            case AuthStatus.restoreFailed:
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _auth.message ?? 'Gagal memuat sesi.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _auth.restore,
                          child: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            case AuthStatus.signedOut:
              return LoginScreen(auth: _auth);
          }
        },
      ),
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

  @override
  void initState() {
    super.initState();
    _initController();

    // Notifikasi berhasil login.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = widget.auth.user;
      final name = user?.name ?? user?.email;
      if (name != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Berhasil login sebagai $name')),
        );
      }
    });
  }

  void _initController() {
    try {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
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

      // Memuat file HTML hasil konversi Figma yang ada di assets
      _controller.loadFlutterAsset('nyaah-lembur.html');
    } catch (e) {
      setState(() {
        _errorMessage = 'Inisialisasi WebView gagal: $e';
        _isLoading = false;
      });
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
            // Tombol keluar (hapus blok ini kalau mengganggu desain).
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filledTonal(
                tooltip: 'Keluar',
                onPressed: widget.auth.busy ? null : widget.auth.logout,
                icon: const Icon(Icons.logout),
              ),
            ),
          ],
        ),
      ),
    );
  }
}