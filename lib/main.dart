import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:async';
import 'package:image_picker/image_picker.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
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
  static const String _ownerAuthUid = 'HcIZNCaUM7S4daO6lJl92TptVg33';
  bool _isLoading = true;
  bool _isAdminPage = false;
  final Map<String, StreamSubscription<dynamic>> _firestoreSubscriptions = {};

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
      final displayName = payload['displayName']?.toString().trim() ?? '';
      UserCredential? credential;

      switch (action) {
        case 'signIn':
          credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: email,
            password: password,
          );
          break;
        case 'signUp':
          credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
          break;
        case 'customToken':
          credential = await FirebaseAuth.instance.signInWithCustomToken(
            payload['token']?.toString() ?? '',
          );
          break;
        case 'signInAnonymously':
          credential = await FirebaseAuth.instance.signInAnonymously();
          break;
        case 'getCurrentUser':
          break;
        case 'updateDisplayName': {
          final activeUser = FirebaseAuth.instance.currentUser;
          if (activeUser == null) {
            throw FirebaseAuthException(
              code: 'user-not-found',
              message: 'لا توجد جلسة مالك نشطة لتحديث الاسم',
            );
          }
          if (displayName.isEmpty) {
            throw FirebaseAuthException(
              code: 'invalid-display-name',
              message: 'اسم المالك لا يمكن أن يكون فارغاً',
            );
          }
          await activeUser.updateDisplayName(displayName);
          await activeUser.reload();
          break;
        }
        case 'signOut':
          await FirebaseAuth.instance.signOut();
          break;
        default:
          throw FirebaseAuthException(
            code: 'invalid-action',
            message: 'Unsupported authentication action',
          );
      }

      final currentUser = credential?.user ?? FirebaseAuth.instance.currentUser;
      response = {
        'id': requestId,
        'success': true,
        'user': currentUser == null
            ? null
            : {
                'uid': currentUser.uid,
                'email': currentUser.email,
                'displayName': currentUser.displayName,
                'isAnonymous': currentUser.isAnonymous,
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


  Future<void> _handleNativeImagePickerMessage(String rawMessage) async {
    Map<String, dynamic> payload;
    try {
      payload = Map<String, dynamic>.from(jsonDecode(rawMessage) as Map);
    } catch (_) {
      return;
    }
    final requestId = payload['id']?.toString();
    if (requestId == null || requestId.isEmpty) return;

    Map<String, dynamic> response;
    try {
      final XFile? image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 42,
        maxWidth: 720,
        maxHeight: 720,
      );
      if (image == null) {
        response = {'id': requestId, 'success': false, 'cancelled': true};
      } else {
        final bytes = await image.readAsBytes();
        response = {
          'id': requestId,
          'success': true,
          'name': image.name,
          'mimeType': image.mimeType ?? 'image/jpeg',
          'base64': base64Encode(bytes),
        };
      }
    } catch (error) {
      response = {
        'id': requestId,
        'success': false,
        'message': error.toString(),
      };
    }

    try {
      final resultJson = jsonEncode(response);
      await _controller.runJavaScript(
        'window.__watinNativeImageResult && window.__watinNativeImageResult($resultJson);',
      );
    } catch (_) {
      // The page may have been closed while the gallery was open.
    }
  }

  dynamic _toWireFirestoreValue(dynamic value) {
    if (value is Timestamp) return value.toDate().millisecondsSinceEpoch;
    if (value is DateTime) return value.millisecondsSinceEpoch;
    if (value is GeoPoint) {
      return {'latitude': value.latitude, 'longitude': value.longitude};
    }
    if (value is DocumentReference) return {'firestorePath': value.path};
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), _toWireFirestoreValue(item)));
    }
    if (value is Iterable) return value.map(_toWireFirestoreValue).toList();
    return value;
  }

  Map<String, dynamic> _wireDocument(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    return {
      'id': snapshot.id,
      'path': snapshot.reference.path,
      'exists': snapshot.exists,
      'data': snapshot.exists ? _toWireFirestoreValue(snapshot.data()) : null,
    };
  }

  Map<String, dynamic> _wireQuerySnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    return {
      'docs': snapshot.docs.map(_wireDocument).toList(),
      'size': snapshot.size,
    };
  }

  Query<Map<String, dynamic>> _buildNativeQuery(Map<String, dynamic> payload) {
    final path = payload['path']?.toString() ?? '';
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance.collection(path);

    final filters = payload['filters'] as List<dynamic>? ?? const [];
    for (final rawFilter in filters) {
      final filter = Map<String, dynamic>.from(rawFilter as Map);
      final field = filter['field']?.toString() ?? '';
      final op = filter['op']?.toString() ?? '==';
      final value = filter['value'];
      switch (op) {
        case '!=':
          query = query.where(field, isNotEqualTo: value);
          break;
        case '<':
          query = query.where(field, isLessThan: value);
          break;
        case '<=':
          query = query.where(field, isLessThanOrEqualTo: value);
          break;
        case '>':
          query = query.where(field, isGreaterThan: value);
          break;
        case '>=':
          query = query.where(field, isGreaterThanOrEqualTo: value);
          break;
        case 'in':
          query = query.where(field, whereIn: List<dynamic>.from(value as List));
          break;
        case 'array-contains':
          query = query.where(field, arrayContains: value);
          break;
        case 'array-contains-any':
          query = query.where(field, arrayContainsAny: List<dynamic>.from(value as List));
          break;
        default:
          query = query.where(field, isEqualTo: value);
      }
    }

    final orders = payload['orders'] as List<dynamic>? ?? const [];
    for (final rawOrder in orders) {
      final order = Map<String, dynamic>.from(rawOrder as Map);
      query = query.orderBy(
        order['field']?.toString() ?? '',
        descending: order['direction']?.toString() == 'desc',
      );
    }

    final lastLimit = payload['limitToLast'];
    final firstLimit = payload['limit'];
    if (lastLimit is num && lastLimit > 0) {
      query = query.limitToLast(lastLimit.toInt());
    } else if (firstLimit is num && firstLimit > 0) {
      query = query.limit(firstLimit.toInt());
    }
    return query;
  }

  Future<void> _sendNativeFirestoreResult(Map<String, dynamic> result) async {
    try {
      final json = jsonEncode(result);
      await _controller.runJavaScript(
        'window.__watinNativeFirestoreResult && window.__watinNativeFirestoreResult($json);',
      );
    } catch (_) {
      // The page may have navigated away before the response was delivered.
    }
  }

  Future<void> _handleNativeFirestoreMessage(String rawMessage) async {
    Map<String, dynamic> payload;
    try {
      payload = Map<String, dynamic>.from(jsonDecode(rawMessage) as Map);
    } catch (_) {
      return;
    }

    final requestId = payload['id']?.toString();
    if (requestId == null || requestId.isEmpty) return;
    final action = payload['action']?.toString() ?? '';
    final path = payload['path']?.toString() ?? '';
    Map<String, dynamic> response = {
      'id': requestId,
      'success': false,
      'code': 'firestore/unknown',
      'message': 'تعذر تنفيذ عملية قاعدة البيانات',
    };

    try {
      switch (action) {
        case 'getDoc': {
          final snapshot = await FirebaseFirestore.instance.doc(path).get();
          response = {
            'id': requestId,
            'success': true,
            'document': _wireDocument(snapshot),
          };
          break;
        }
        case 'getDocs': {
          final snapshot = await _buildNativeQuery(payload).get();
          response = {
            'id': requestId,
            'success': true,
            'snapshot': _wireQuerySnapshot(snapshot),
          };
          break;
        }
        case 'setDoc': {
          final data = Map<String, dynamic>.from((payload['data'] as Map?) ?? const {});
          await FirebaseFirestore.instance.doc(path).set(
            data,
            SetOptions(merge: payload['merge'] == true),
          );
          response = {'id': requestId, 'success': true};
          break;
        }
        case 'updateDoc': {
          final data = Map<String, dynamic>.from((payload['data'] as Map?) ?? const {});
          await FirebaseFirestore.instance.doc(path).update(data);
          response = {'id': requestId, 'success': true};
          break;
        }
        case 'deleteDoc': {
          await FirebaseFirestore.instance.doc(path).delete();
          response = {'id': requestId, 'success': true};
          break;
        }
        case 'addDoc': {
          final data = Map<String, dynamic>.from((payload['data'] as Map?) ?? const {});
          final reference = await FirebaseFirestore.instance.collection(path).add(data);
          response = {
            'id': requestId,
            'success': true,
            'reference': {'id': reference.id, 'path': reference.path},
          };
          break;
        }
        case 'batch': {
          final batch = FirebaseFirestore.instance.batch();
          final operations = payload['operations'] as List<dynamic>? ?? const [];
          for (final rawOperation in operations) {
            final operation = Map<String, dynamic>.from(rawOperation as Map);
            final reference = FirebaseFirestore.instance.doc(operation['path'].toString());
            final data = Map<String, dynamic>.from((operation['data'] as Map?) ?? const {});
            switch (operation['type']) {
              case 'set':
                batch.set(reference, data, SetOptions(merge: operation['merge'] == true));
                break;
              case 'update':
                batch.update(reference, data);
                break;
              case 'delete':
                batch.delete(reference);
                break;
            }
          }
          await batch.commit();
          response = {'id': requestId, 'success': true};
          break;
        }
        case 'subscribe': {
          final subscriptionId = payload['subscriptionId']?.toString() ?? requestId;
          await _firestoreSubscriptions.remove(subscriptionId)?.cancel();
          final isDocument = payload['kind']?.toString() == 'document';
          final Stream<dynamic> stream = isDocument
              ? FirebaseFirestore.instance.doc(path).snapshots()
              : _buildNativeQuery(payload).snapshots();
          final subscription = stream.listen(
            (snapshot) {
              final wireSnapshot = isDocument
                  ? _wireDocument(snapshot as DocumentSnapshot<Map<String, dynamic>>)
                  : _wireQuerySnapshot(snapshot as QuerySnapshot<Map<String, dynamic>>);
              _sendNativeFirestoreResult({
                'id': subscriptionId,
                'event': true,
                'kind': isDocument ? 'document' : 'query',
                'success': true,
                'snapshot': wireSnapshot,
              });
            },
            onError: (Object error) {
              _sendNativeFirestoreResult({
                'id': subscriptionId,
                'event': true,
                'success': false,
                'code': error is FirebaseException ? error.code : 'firestore/listener-error',
                'message': error.toString(),
              });
            },
          );
          _firestoreSubscriptions[subscriptionId] = subscription;
          response = {'id': requestId, 'success': true};
          break;
        }
        case 'unsubscribe': {
          final subscriptionId = payload['subscriptionId']?.toString() ?? '';
          final subscription = _firestoreSubscriptions.remove(subscriptionId);
          await subscription?.cancel();
          response = {'id': requestId, 'success': true};
          break;
        }
        default:
          throw StateError('Unsupported Firestore action: $action');
      }
    } catch (error) {
      response = {
        'id': requestId,
        'success': false,
        'code': error is FirebaseException ? 'firestore/${error.code}' : 'firestore/native-error',
        'message': error.toString(),
      };
    }

    await _sendNativeFirestoreResult(response);
  }

  void _clearNativeFirestoreSubscriptions() {
    final subscriptions = _firestoreSubscriptions.values.toList();
    _firestoreSubscriptions.clear();
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
  }

  Future<void> _notifyOwnerDashboardFailure(String message) async {
    final payload = jsonEncode({
      'success': false,
      'message': message,
    });
    try {
      await _controller.runJavaScript(
        'window.__watinOwnerDashboardResult?.($payload);',
      );
    } catch (_) {
      // The home page may already have navigated; there is nothing to notify.
    }
  }

  Future<void> _handleOpenAdminMessage(String message) async {
    if (message == 'open') {
      // Open only from the already authenticated owner session. Do not refresh
      // or replace Firebase auth here; the dashboard reuses the working session.
      if (FirebaseAuth.instance.currentUser?.uid != _ownerAuthUid) {
        debugPrint('WATIN owner dashboard denied: no verified owner session.');
        await _notifyOwnerDashboardFailure(
          'تعذر التحقق من جلسة المالك. أعد تسجيل الدخول ثم حاول مجدداً.',
        );
        return;
      }
      try {
        _clearNativeFirestoreSubscriptions();
        _isAdminPage = true;
        await _controller.loadFlutterAsset('assets/html/admin.html');
      } catch (error) {
        _isAdminPage = false;
        await _notifyOwnerDashboardFailure('تعذر تحميل لوحة المالك: $error');
        debugPrint('WATIN admin page load failed: $error');
      }
      return;
    }

    if (message == 'close') {
      if (!_isAdminPage) return;
      try {
        _clearNativeFirestoreSubscriptions();
        _isAdminPage = false;
        await _controller.loadFlutterAsset('assets/html/index.html');
      } catch (error) {
        debugPrint('WATIN return to app failed: $error');
      }
    }
  }

  Future<void> _setupWebView() async {
    _controller = WebViewController();
    await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _controller.setBackgroundColor(const Color(0xFF0A0A0A));
    await _controller.setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: (_) {
          _clearNativeFirestoreSubscriptions();
          if (mounted) setState(() => _isLoading = true);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _isLoading = false);
        },
        onWebResourceError: (error) {
          final detail = 'WEB RESOURCE ERROR: ${error.errorCode} ${error.description} URL=${error.url}';
          debugPrint('WATIN $detail');
          _controller.runJavaScript(
            'window.__watinRecordBootError?.(${jsonEncode(detail)});',
          ).catchError((_) {});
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
    await _controller.addJavaScriptChannel(
      'NativeFirebaseStore',
      onMessageReceived: (JavaScriptMessage message) {
        _handleNativeFirestoreMessage(message.message);
      },
    );
    await _controller.addJavaScriptChannel(
      'NativeOpenAdmin',
      onMessageReceived: (JavaScriptMessage message) {
        _handleOpenAdminMessage(message.message);
      },
    );
    await _controller.addJavaScriptChannel(
      'NativeImagePicker',
      onMessageReceived: (JavaScriptMessage message) {
        _handleNativeImagePickerMessage(message.message);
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
  void dispose() {
    _clearNativeFirestoreSubscriptions();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back button يرجع لصفحة سابقة في الـ WebView مش يخرج من التطبيق
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        if (_isAdminPage) {
          await _handleOpenAdminMessage('close');
          return;
        }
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
