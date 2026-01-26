import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionHelper {
  /// Requests all necessary permissions for the app to function correctly.
  /// This should be called on app startup (e.g., in HomeScreen).
  static Future<void> requestInitialPermissions() async {
    if (kIsWeb) return; // No permissions needed on startup for web

    if (defaultTargetPlatform == TargetPlatform.android) {
      await _requestAndroidPermissions();
    }
    // Add iOS or other platform permission logic here if needed
  }

  static Future<void> _requestAndroidPermissions() async {
    // Request Notification permission (required for Foreground Service on Android 13+)
    if (await Permission.notification.status.isDenied) {
      await Permission.notification.request();
    }

    // Request Ignore Battery Optimizations (to keep service running in background)
    // Note: detailed implementation might depend on specific app needs, 
    // but requesting it helps with background persistence.
    if (await Permission.ignoreBatteryOptimizations.status.isDenied) {
      await Permission.ignoreBatteryOptimizations.request();
    }

    // Request Camera/Microphone if we were using them (we are screen sharing, but good to have if we add it)
    // keeping it minimal for now to avoid overwhelming user
  }
}
