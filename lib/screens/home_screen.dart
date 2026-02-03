import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../utils/permission_helper.dart';
import '../services/webrtc_service.dart';
import '../services/firebase_signaling_service.dart';
import '../utils/error_handler.dart';
import 'viewer_screen.dart';

// Conditional import for web
import 'web_touch_helper_stub.dart'
    if (dart.library.html) 'web_touch_helper.dart'
    as web_helper;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  // WebRTC & Host State
  late final WebRTCService _webrtcService;
  bool _isSharing = false;
  String? _connectionId;
  MediaStream? _localStream;
  bool _isPermissionsGranted = false;
  bool _isStopping = false;
  bool _isRedirectingToSettings = false;

  static const MethodChannel _touchChannel = MethodChannel(
    'com.example.remote_control/touch',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _webrtcService = WebRTCService(
      onControlEvent: _handleControlEvent,
      onConnectionStateChange: (state) {
        print('[HOST] Connection state changed: $state');
      },
      onStatusChange: (status) {
        if (mounted &&
            (status == 'ended' || status == 'disconnected') &&
            _isSharing &&
            !_isStopping) {
          _resetConnection();
        }
      },
    );

    _initApp();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _webrtcService.dispose();
    _localStream?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    print('[HomeScreen] App Lifecycle State: $state');

    // If we're returning from settings and permissions are now granted, start sharing
    if (state == AppLifecycleState.resumed && _isRedirectingToSettings) {
      _checkPermissionsAndStart();
    }
  }

  Future<void> _checkPermissionsAndStart() async {
    final granted = await PermissionHelper.arePermissionsFullyGranted();
    if (mounted) {
      setState(() {
        _isPermissionsGranted = granted;
        if (granted) {
          _isRedirectingToSettings = false;
        }
      });

      if (granted) {
        // Give the OS a tiny moment to fully resume the UI before triggering the popup
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted && _isPermissionsGranted) {
            _startSharing();
          }
        });
      }
    }
  }

  Future<void> _initApp() async {
    // 1. SKIP permissions on Web
    if (kIsWeb) {
      setState(() {
        _isPermissionsGranted = true; // Assume granted or not needed
      });
      return;
    }

    // 2. Request initial permissions (Mobile only)
    await PermissionHelper.requestInitialPermissions();

    // 3. Check if already granted
    final granted = await PermissionHelper.arePermissionsFullyGranted();
    setState(() {
      _isPermissionsGranted = granted;
    });

    // 4. If granted, start sharing automatically (Mobile only)
    if (granted) {
      _startSharing();
    }
  }

  Future<void> _startSharing() async {
    if (_isSharing) return;

    try {
      // Retrieve or generate static connection ID
      final prefs = await SharedPreferences.getInstance();
      String? storedId = prefs.getString('static_connection_id');

      if (storedId == null) {
        final uuid = const Uuid();
        storedId = uuid.v4().substring(0, 8).toUpperCase();
        await prefs.setString('static_connection_id', storedId);
      }

      _connectionId = storedId;
      setState(() {
        _isSharing = true;
      });

      // Clear any old signaling data
      await FirebaseSignalingService.resetConnection(_connectionId!);

      // Initialize WebRTC
      await _webrtcService.initialize();
      await _webrtcService.setConnectionId(_connectionId!, isHost: true);

      // Start screen capture
      _localStream = await _webrtcService.startScreenCapture();

      // Create data channel for remote control
      await _webrtcService.createDataChannel('control');

      // Default remote control to enabled for background automation
      await FirebaseSignalingService.setRemoteControlEnabled(
        _connectionId!,
        true,
      );

      // Create offer
      await _webrtcService.createOffer();

      // Enable Wakelock
      await WakelockPlus.enable();
      print('[HOST] Automatic sharing started with ID: $_connectionId');
    } catch (e) {
      print('[HOST] Failed to start automatic sharing: $e');
      if (mounted) {
        setState(() {
          _isSharing = false;
        });
      }
    }
  }

  void _resetConnection() {
    print('[HOST] Viewer disconnected. Resetting for new connection...');
    _webrtcService.resetForNewConnection(remoteControlEnabled: true).catchError(
      (e) {
        print('[HOST] Error resetting connection: $e');
      },
    );
  }

  void _handleControlEvent(Map<String, dynamic> event) {
    final type = event['type'] as String;
    print('Received control event: $type');

    switch (type) {
      case 'tap':
        _handleTap(event['x'] as double, event['y'] as double);
        break;
      case 'drag':
        _handleDrag(
          event['x'] as double,
          event['y'] as double,
          event['deltaX'] as double? ?? 0.0,
          event['deltaY'] as double? ?? 0.0,
        );
        break;
      case 'scroll':
        _handleScroll(
          event['deltaX'] as double? ?? 0.0,
          event['deltaY'] as double? ?? 0.0,
        );
        break;
    }
  }

  // --- Touch Injection Logic (Simplified copies from HostScreen) ---
  Future<void> _handleTap(double x, double y) async {
    try {
      if (kIsWeb) {
        final dimensions =
            await web_helper.WebTouchHelper.getScreenDimensions();
        final absoluteX = (x * (dimensions['width']?.toDouble() ?? 1920.0))
            .toInt();
        final absoluteY = (y * (dimensions['height']?.toDouble() ?? 1080.0))
            .toInt();
        await web_helper.WebTouchHelper.simulateClick(absoluteX, absoluteY);
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        final screenDimensions = await _touchChannel.invokeMethod<Map>(
          'getScreenDimensions',
        );
        final screenWidth =
            (screenDimensions?['width'] as num?)?.toInt() ?? 1080;
        final screenHeight =
            (screenDimensions?['height'] as num?)?.toInt() ?? 1920;
        await _touchChannel.invokeMethod('tap', {
          'x': (x * screenWidth).toInt(),
          'y': (y * screenHeight).toInt(),
        });
      }
    } catch (e) {
      print('Tap error: $e');
    }
  }

  Future<void> _handleDrag(
    double x,
    double y,
    double deltaX,
    double deltaY,
  ) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final screenDimensions = await _touchChannel.invokeMethod<Map>(
          'getScreenDimensions',
        );
        final screenWidth =
            (screenDimensions?['width'] as num?)?.toInt() ?? 1080;
        final screenHeight =
            (screenDimensions?['height'] as num?)?.toInt() ?? 1920;
        await _touchChannel.invokeMethod('drag', {
          'startX': (x * screenWidth).toInt(),
          'startY': (y * screenHeight).toInt(),
          'endX': ((x + deltaX) * screenWidth).toInt(),
          'endY': ((y + deltaY) * screenHeight).toInt(),
        });
      }
    } catch (e) {
      print('Drag error: $e');
    }
  }

  Future<void> _handleScroll(double deltaX, double deltaY) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final screenDimensions = await _touchChannel.invokeMethod<Map>(
          'getScreenDimensions',
        );
        final screenWidth =
            (screenDimensions?['width'] as num?)?.toInt() ?? 1080;
        final screenHeight =
            (screenDimensions?['height'] as num?)?.toInt() ?? 1920;
        await _touchChannel.invokeMethod('scroll', {
          'x': (screenWidth / 2).toInt(),
          'y': (screenHeight / 2).toInt(),
          'deltaX': (deltaX * screenWidth).toInt(),
          'deltaY': (deltaY * screenHeight).toInt(),
        });
      }
    } catch (e) {
      print('Scroll error: $e');
    }
  }

  String getPlatformName() {
    if (kIsWeb) return 'Web';
    if (defaultTargetPlatform == TargetPlatform.android) return 'Android';
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'iOS';
    return 'Android';
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isTablet = screenWidth > 600;
    final padding = isTablet ? 32.0 : 24.0;

    return Scaffold(
      extendBodyBehindAppBar: true,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: const [
              Color(0xFFF3F4F6), // Cool gray light
              Color(0xFFE5E7EB), // Cool gray medium
              Color(0xFFF9FAFB), // White/Off-white
            ],
            stops: const [0.0, 0.5, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Header & Host Connection Info (HIDDEN ON WEB)
              if (!kIsWeb) ...[
                Padding(
                  padding: EdgeInsets.all(padding),
                  child: Column(
                    children: [
                      _buildHeader(),
                      const SizedBox(height: 24),
                      _buildConnectionSection(),
                    ],
                  ),
                ),
              ] else ...[
                // Web Header
                Padding(
                  padding: EdgeInsets.only(top: padding * 2, bottom: padding),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.blue.withOpacity(0.2),
                              blurRadius: 20,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.desktop_mac_rounded,
                          size: 48,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Remote Control Web',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1F2937),
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Connect to control remote devices securely',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Permission Request if needed (Mobile only)
              if (!_isPermissionsGranted && !kIsWeb) _buildPermissionBanner(),

              // Role Cards (Only Viewer card remains)
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: padding),
                      child: _buildRoleCard(
                        context,
                        icon: Icons.personal_video_rounded,
                        title: 'Connect to Remote',
                        subtitle: 'Enter ID to access device',
                        // Richer, premium gradient
                        gradient: const [
                          Color(0xFF2563EB), // Primary Blue
                          Color(0xFF4F46E5), // Indigo
                        ],
                        onTap: () async {
                          HapticFeedback.mediumImpact();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const ViewerScreen(),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),

              // Footer / Version info (Optional cleanup)
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Text(
                  'v1.0.1 • Secure Connection',
                  style: TextStyle(color: Colors.grey.shade400, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue.shade100,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.screen_share, size: 32, color: Colors.blue),
        ),
        const SizedBox(height: 12),
        Text(
          'Remote ${getPlatformName()} Control',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }

  Widget _buildConnectionSection() {
    if (_connectionId == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10)],
        ),
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.shade100.withOpacity(0.5),
            blurRadius: 15,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.wifi_tethering, color: Colors.green, size: 20),
              const SizedBox(width: 8),
              Text(
                'YOUR CONNECTION ID',
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _connectionId!,
                    style: const TextStyle(
                      fontSize: 32, // Slightly reduced base size
                      fontWeight: FontWeight.w900,
                      color: Colors.blue,
                      letterSpacing: 4,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(
                  Icons.copy_rounded,
                  color: Colors.blue,
                  size: 24,
                ),
                tooltip: 'Copy ID',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _connectionId!));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('ID copied to clipboard'),
                      behavior: SnackBarBehavior.floating,
                      backgroundColor: Colors.green,
                      duration: Duration(seconds: 2),
                    ),
                  );
                  HapticFeedback.lightImpact();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Keep this app open for remote access',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionBanner() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange.shade800),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Accessibility permissions required for remote control.',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              setState(() {
                _isRedirectingToSettings = true;
              });
              await PermissionHelper.openAccessibilitySettings();
            },
            child: const Text('Enable in Settings'),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Color> gradient,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          // Enhanced multi-layer shadow for "floating" effect
          BoxShadow(
            color: gradient[0].withOpacity(0.25),
            blurRadius: 30,
            offset: const Offset(0, 15),
            spreadRadius: -5,
          ),
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          highlightColor: Colors.white.withOpacity(0.1),
          splashColor: Colors.white.withOpacity(0.2),
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: Colors.white.withOpacity(0.15),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(0.2),
                      width: 1,
                    ),
                  ),
                  child: Icon(icon, size: 36, color: Colors.white),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.white.withOpacity(0.9),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
