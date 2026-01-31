import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionHelper {
  static const MethodChannel _touchChannel = MethodChannel(
    'com.example.remote_control/touch',
  );

  /// Requests all necessary permissions for the app to function correctly.
  /// This should be called on app startup (e.g., in HomeScreen).
  static Future<void> requestInitialPermissions() async {
    if (kIsWeb) return; // No permissions needed on startup for web

    if (defaultTargetPlatform == TargetPlatform.android) {
      await _requestAndroidPermissions();
    }
  }

  static Future<void> _requestAndroidPermissions() async {
    // 1. Request Notification permission (required for Foreground Service on Android 13+)
    if (await Permission.notification.status.isDenied) {
      await Permission.notification.request();
    }

    // 2. Request Ignore Battery Optimizations (to keep service running in background)
    if (await Permission.ignoreBatteryOptimizations.status.isDenied) {
      await Permission.ignoreBatteryOptimizations.request();
    }

    // 3. Accessibility Service Check
    // We only check it here; the actual redirection usually happens in UI context
    // or via a dedicated button, but we can try to trigger the settings once.
    final accessibilityEnabled = await isAccessibilityServiceEnabled();
    if (!accessibilityEnabled) {
      print('[PermissionHelper] Accessibility service NOT enabled');
    }
  }

  static Future<bool> isAccessibilityServiceEnabled() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _touchChannel.invokeMethod<bool>('checkAccessibilityEnabled') ?? false;
    } catch (e) {
      print('[PermissionHelper] Error checking accessibility: $e');
      return false;
    }
  }

  static Future<void> openAccessibilitySettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _touchChannel.invokeMethod('openAccessibilitySettings');
    } catch (e) {
      print('[PermissionHelper] Error opening settings: $e');
    }
  }

  /// Checks if all critical permissions (Notifications and Accessibility) are granted.
  static Future<bool> arePermissionsFullyGranted() async {
    if (kIsWeb) return true;
    
    if (defaultTargetPlatform == TargetPlatform.android) {
      final notificationStatus = await Permission.notification.status;
      final accessibilityEnabled = await isAccessibilityServiceEnabled();
      
      return notificationStatus.isGranted && accessibilityEnabled;
    }
    
    return true;
  }
}
