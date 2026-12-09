import 'package:flutter/material.dart';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // شاشة كاملة بدون status bar — نفس إحساس التطبيق الأصلي
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
  ));

  // Portrait فقط
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(const WatinApp());
}

class WatinApp extends StatelessWidget {
  const WatinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'وتين',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true),
      home: const SplashGate(),
    );
  }
}

// ─── Splash: نطلب الصلاحيات قبل ما نفتح الـ WebView ──────────────────────────
class SplashGate extends StatefulWidget {
  const SplashGate({super.key});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  @override
  void initState() {
    super.initState();
    _initAndNavigate();
  }

  Future<void> _initAndNavigate() async {
    // نطلب المايك هنا على مستوى Android — مش WebView
    await Permission.microphone.request();

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const ChatWebViewPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF7ED9C3),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'وتين',
              style: TextStyle(
                fontSize: 42,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 16),
            CircularProgressIndicator(color: Colors.white),
          ],
        ),
      ),
    );
  }
}

// ─── الصفحة الرئيسية: WebView محسّن بالكامل ──────────────────────────────────
class ChatWebViewPage extends StatefulWidget {
  const ChatWebViewPage({super.key});

  @override
  State<ChatWebViewPage> createState() => _ChatWebViewPageState();
}

class _ChatWebViewPageState extends State<ChatWebViewPage> {
  late final WebViewController _controller;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _setupWebView();
  }

  Future<void> _handleFirebaseAuthMessage(String rawMessage) async {
    Map<String, dynamic> payload;
    try {
      payload = jsonDecode(rawMessage) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final requestId = payload['id']?.toString();
    if (requestId == null || requestId.isEmpty) return;

    Map<String, dynamic> response;
    try {
      final action = payload['action']?.toString() ?? '';
      final email = payload['email']?.toString() ?? '';
      final password = payload['password']?.toString() ?? '';
      User? user;

      switch (action) {
        case 'signIn':
          user = (await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: email,
            password: password,
          )).user;
          break;
        case 'signUp':
          user = (await FirebaseAuth.instance.createUserWithEmailAndPassword(
            email: email,
            password: password,
          )).user;
          break;
        case 'customToken':
          user = (await FirebaseAuth.instance.signInWithCustomToken(
            payload['token']?.toString() ?? '',
          )).user;
          break;
        case 'signInAnonymously':
          user = (await FirebaseAuth.instance.signInAnonymously()).user;
          break;
        case 'getCurrentUser':
          user = FirebaseAuth.instance.currentUser;
          break;
        case 'signOut':
          await FirebaseAuth.instance.signOut();
          user = null;
          break;
        default:
          throw FirebaseAuthException(
            code: 'invalid-action',
            message: 'Unsupported authentication action',
          );
      }

      response = {
        'id': requestId,
        'success': true,
        'user': user == null
            ? null
            : {
                'uid': user.uid,
                'email': user.email,
              },
      };
    } on FirebaseAuthException catch (error) {
      response = {
        'id': requestId,
        'success': false,
        'code': 'auth/${error.code}',
        'message': error.message ?? 'Firebase Authentication failed',
      };
    } catch (error) {
      response = {
        'id': requestId,
        'success': false,
        'code': 'auth/internal-error',
        'message': error.toString(),
      };
    }

    final resultJson = jsonEncode(response);
    try {
      await _controller.runJavaScript(
        'window.__watinNativeAuthResult && window.__watinNativeAuthResult($resultJson);',
      );
    } catch (_) {
      // Ignore a response if the WebView has already been closed.
    }
  }

  Future<void> _setupWebView() async {
    _controller = WebViewController();
    await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _controller.setBackgroundColor(const Color(0xFF0A0A0A));
    await _controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _isLoading = false);
        },
        onNavigationRequest: (req) {
          // خليه يفتح الـ HTML بس — أي رابط تاني يتجاهله
          if (req.url.startsWith('file://') ||
              req.url.startsWith('about:') ||
              req.url.contains('assets/html')) {
            return NavigationDecision.navigate;
          }
          return NavigationDecision.prevent;
        },
      ),
    );

    // يجب تسجيل قناة المصادقة قبل تحميل صفحة HTML حتى لا يسبقها WebView.
    await _controller.addJavaScriptChannel(
      'NativeFirebaseAuth',
      onMessageReceived: (JavaScriptMessage message) {
        _handleFirebaseAuthMessage(message.message);
      },
    );
    await _controller.loadFlutterAsset('assets/html/index.html');


    // الإعدادات الخاصة بـ Android — دي اللي بتحل مشكلة الأنيميشن والمايك
    if (_controller.platform is AndroidWebViewController) {
      final androidCtrl = _controller.platform as AndroidWebViewController;

      // ✅ 1. تشغيل الصوت بدون ما المستخدم يضغط زرار
      androidCtrl.setMediaPlaybackRequiresUserGesture(false);

      // ✅ 2. السماح بصلاحيات المايك من داخل الـ WebView
      androidCtrl.setOnPlatformPermissionRequest((request) {
        request.grant();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back button يرجع لصفحة سابقة في الـ WebView مش يخرج من التطبيق
      canPop: false,
      onPopInvoked: (didPop) async {
        if (await _controller.canGoBack()) {
          _controller.goBack();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A0A0A),
        body: SafeArea(
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              // Loading indicator أثناء تحميل الـ HTML
              if (_isLoading)
                const ColoredBox(
                  color: Color(0xFF7ED9C3),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'وتين',
                          style: TextStyle(
                            fontSize: 42,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(height: 16),
                        CircularProgressIndicator(color: Colors.white),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
