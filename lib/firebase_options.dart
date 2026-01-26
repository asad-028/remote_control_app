// File generated manually based on user input for Web configuration
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    // For other platforms, we expect GoogleService-Info.plist and google-services.json
    // to be used by the default Firebase.initializeApp() call (without options).
    // If we wanted to use Dart-only initialization for them, we'd need their keys here.
    throw UnsupportedError(
      'DefaultFirebaseOptions have not been configured for macos/android/ios - '
      'please rely on the native configuration files or run flutterfire configure.',
    );
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAsvHdAQTYdQ2QKtr0bYWXBRGw5Rlmpm3o',
    appId: '1:1009402727270:web:880d5ff1343e1c52efd6a7',
    messagingSenderId: '1009402727270',
    projectId: 'loan-app-cb49c',
    authDomain: 'loan-app-cb49c.firebaseapp.com',
    databaseURL: 'https://loan-app-cb49c-default-rtdb.firebaseio.com',
    storageBucket: 'loan-app-cb49c.firebasestorage.app',
    measurementId: 'G-FP484VFH0X',
  );
}
