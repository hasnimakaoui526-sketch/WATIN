// Firebase configuration for WATIN
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        return android;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDl21yOWxR1RCIe85VamuJxFmI3psYYwG4',
    appId: '1:515051218174:web:5f444a381ef24f2a5031af',
    messagingSenderId: '515051218174',
    projectId: 'watin-6521d',
    storageBucket: 'watin-6521d.firebasestorage.app',
    authDomain: 'watin-6521d.firebaseapp.com',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyB8OVOM0XDL87dYNDaC7aD1ov0XOfeUfUE',
    appId: '1:515051218174:android:5a3675ef525769b55031af',
    messagingSenderId: '515051218174',
    projectId: 'watin-6521d',
    storageBucket: 'watin-6521d.firebasestorage.app',
  );

  // iOS is not configured yet; register an iOS app in Firebase before using this target.
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDl21yOWxR1RCIe85VamuJxFmI3psYYwG4',
    appId: '1:515051218174:web:5f444a381ef24f2a5031af',
    messagingSenderId: '515051218174',
    projectId: 'watin-6521d',
    storageBucket: 'watin-6521d.firebasestorage.app',
    authDomain: 'watin-6521d.firebaseapp.com',
  );
}
