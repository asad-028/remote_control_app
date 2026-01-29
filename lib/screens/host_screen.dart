import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback, MethodChannel;

// Conditional import for web
import 'web_touch_helper_stub.dart'
    if (dart.library.html) 'web_touch_helper.dart' as web_helper;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:uuid/uuid.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/webrtc_service.dart';
import '../services/firebase_signaling_service.dart';
import '../services/firebase_signaling_service.dart';
import '../utils/error_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class HostScreen extends StatefulWidget {
  const HostScreen({super.key});

  @override
  State<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends State<HostScreen> {
  late final WebRTCService _webrtcService;
  bool _isSharing = false;
  bool _allowRemoteControl = false;
  String? _connectionId;
  MediaStream? _localStream;
  RTCVideoRenderer? _localRenderer;
  static const MethodChannel _touchChannel = MethodChannel(
    'com.example.remote_control/touch',
  );
  bool _isStopping = false; // Flag to track if we are intentionally stopping

  @override
  void initState() {
    super.initState();
    _webrtcService = WebRTCService(
      onControlEvent: _handleControlEvent,
      onConnectionStateChange: (state) {
        if (state ==
                RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          if (!_isStopping && _isSharing && mounted) {
            // Check if it was a graceful disconnect from the other side (handled via status listener usually)
            // But if we get here and connection ID is still active, we might want to reset
            // We'll delay slightly to let status listener fire if it was graceful
            print(
              '[HOST] Connection state: $state. Waiting for status update or reconnect.',
            );
          }
        }
      },
      onStatusChange: (status) {
        if (mounted) {
          // Only react to "ended" if we are actually sharing and not stopping
          // And ignore if we JUST reset it (though reset sets it to 'waiting')
          if ((status == 'ended' || status == 'disconnected') &&
              _isSharing &&
              !_isStopping) {
            print(
              '[HOST] Viewer ended connection. Resetting for new connection...',
            );

            _webrtcService
                .resetForNewConnection(
                  remoteControlEnabled: _allowRemoteControl,
                )
                .then((_) {
                  if (mounted) {
                    ErrorHandler.showInfo(
                      context,
                      'Viewer disconnected. Waiting for new connection...',
                      duration: const Duration(seconds: 3),
                    );
                  }
                })
                .catchError((e) {
                  print('[HOST] Error resetting connection: $e');
                  if (mounted) {
                    ErrorHandler.showError(
                      context,
                      'Error resetting connection: $e',
                    );
                  }
                });
          }
        }
      },
    );
    _initRenderer();
  }

  void _handleControlEvent(Map<String, dynamic> event) {
    if (!_allowRemoteControl) return;

    final type = event['type'] as String;
    print('Received control event: $type');

    // Handle different control event types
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
      default:
        print('Unknown control event type: $type');
    }
  }

  Future<void> _checkAccessibilityService() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      final enabled = await _touchChannel.invokeMethod<bool>(
        'checkAccessibilityEnabled',
      );
      if (enabled == false && mounted) {
        // Show dialog to enable accessibility service
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Enable Accessibility Service'),
            content: const Text(
              'To enable remote touch control, please enable the Remote Control accessibility service.\n\n'
              'This allows the app to inject touch events on your device.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  _touchChannel.invokeMethod('openAccessibilitySettings');
                },
                child: const Text('Open Settings'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      print('[HOST] Error checking accessibility service: $e');
    }
  }

  Future<void> _handleTap(double x, double y) async {
    print('[HOST] Tap at relative position: ($x, $y)');

    try {
      if (kIsWeb) {
        // Web platform - use JavaScript to simulate clicks
        try {
          // Get screen dimensions from JavaScript
          final dimensions = await web_helper.WebTouchHelper.getScreenDimensions();
          
          final screenWidth = dimensions['width']?.toDouble() ?? 1920.0;
          final screenHeight = dimensions['height']?.toDouble() ?? 1080.0;
          
          // Convert relative coordinates to absolute screen coordinates
          final absoluteX = (x * screenWidth).toInt();
          final absoluteY = (y * screenHeight).toInt();
          
          print('[HOST] Web: Injecting tap at absolute position: ($absoluteX, $absoluteY)');
          print('[HOST] Web: Screen dimensions: ${screenWidth}x$screenHeight');
          
          // Call JavaScript function to simulate click
          final result = await web_helper.WebTouchHelper.simulateClick(absoluteX, absoluteY);
          
          if (result) {
            print('[HOST] Web: Tap injected successfully');
          } else {
            print('[HOST] Web: Tap injection failed or function not available');
            if (mounted) {
              ErrorHandler.showInfo(
                context,
                'Touch injection may not work on all web pages due to browser security restrictions.',
                duration: const Duration(seconds: 3),
              );
            }
          }
        } catch (e) {
          print('[HOST] Web: Error injecting tap: $e');
          if (mounted) {
            ErrorHandler.showInfo(
              context,
              'Web touch control: $e',
              duration: const Duration(seconds: 3),
            );
          }
        }
      } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        // Check if accessibility service is enabled
        final enabled = await _touchChannel.invokeMethod<bool>(
          'checkAccessibilityEnabled',
        );
        if (enabled == false) {
          if (mounted) {
            _checkAccessibilityService();
          }
          return;
        }

        // Get ACTUAL device screen dimensions (not Flutter app size)
        final screenDimensions = await _touchChannel.invokeMethod<Map>(
          'getScreenDimensions',
        );
        final screenWidth = (screenDimensions?['width'] as num?)?.toInt() ?? 1080;
        final screenHeight = (screenDimensions?['height'] as num?)?.toInt() ?? 1920;
        final rotation = (screenDimensions?['rotation'] as num?)?.toInt() ?? 0;

        // Convert relative coordinates to absolute screen coordinates
        final absoluteX = (x * screenWidth).toInt();
        final absoluteY = (y * screenHeight).toInt();

        print(
          '[HOST] Touch Event - Rel($x, $y) mapped to Screen(${screenWidth}x$screenHeight, rot:$rotation) -> Abs($absoluteX, $absoluteY)',
        );

        // Safeguard: Log if mapping seems unusual (e.g. out of bounds)
        if (absoluteX < 0 || absoluteX >= screenWidth || absoluteY < 0 || absoluteY >= screenHeight) {
          print('[HOST] WARNING: Mapped coordinate out of bounds! Check orientation sync.');
        }

        // Call native method to inject touch event
        try {
          final result = await _touchChannel.invokeMethod('tap', {
            'x': absoluteX,
            'y': absoluteY,
          });
          
          if (result == false) {
            print('[HOST] Tap injection failed via native call');
          }
        } catch (e) {
          print('[HOST] Error calling tap method: $e');
        }
      } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        // iOS implementation would go here
        print('[HOST] iOS touch injection not yet implemented');
      }
    } catch (e) {
      print('[HOST] Error injecting tap: $e');
    }
  }

  Future<void> _handleDrag(
    double x,
    double y,
    double deltaX,
    double deltaY,
  ) async {
    try {
      if (kIsWeb) {
        // ... (existing web logic)
      } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final screenDimensions = await _touchChannel.invokeMethod<Map>('getScreenDimensions');
        final screenWidth = (screenDimensions?['width'] as num?)?.toInt() ?? 1080;
        final screenHeight = (screenDimensions?['height'] as num?)?.toInt() ?? 1920;

        final startX = (x * screenWidth).toInt();
        final startY = (y * screenHeight).toInt();
        final endX = ((x + deltaX) * screenWidth).toInt();
        final endY = ((y + deltaY) * screenHeight).toInt();

        print('[HOST] Drag Event - Rel($x, $y) -> RelDelta($deltaX, $deltaY) on Screen(${screenWidth}x$screenHeight) -> AbsStart($startX, $startY) -> AbsEnd($endX, $endY)');

        await _touchChannel.invokeMethod('drag', {
          'startX': startX,
          'startY': startY,
          'endX': endX,
          'endY': endY,
        });
      }
    } catch (e) {
      print('[HOST] Error injecting drag: $e');
    }
  }

  Future<void> _handleScroll(double deltaX, double deltaY) async {
    try {
      if (kIsWeb) {
        // ... (existing web logic)
      } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final screenDimensions = await _touchChannel.invokeMethod<Map>('getScreenDimensions');
        final screenWidth = (screenDimensions?['width'] as num?)?.toInt() ?? 1080;
        final screenHeight = (screenDimensions?['height'] as num?)?.toInt() ?? 1920;

        final centerX = (screenWidth / 2).toInt();
        final centerY = (screenHeight / 2).toInt();
        final scrollX = (deltaX * screenWidth).toInt();
        final scrollY = (deltaY * screenHeight).toInt();

        print('[HOST] Scroll Event - RelDelta($deltaX, $deltaY) on Screen(${screenWidth}x$screenHeight) -> AbsCenter($centerX, $centerY) -> AbsDelta($scrollX, $scrollY)');

        await _touchChannel.invokeMethod('scroll', {
          'x': centerX,
          'y': centerY,
          'deltaX': scrollX,
          'deltaY': scrollY,
        });
      }
    } catch (e) {
      print('[HOST] Error injecting scroll: $e');
    }
  }

  Future<void> _initRenderer() async {
    if (_localRenderer != null) {
      await _localRenderer!.dispose();
    }
    _localRenderer = RTCVideoRenderer();
    await _localRenderer!.initialize();
  }

  Future<void> _startSharing() async {
    try {
      // Request notification permission for Android 13+ before starting screen sharing
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          final status = await Permission.notification.request();
          if (status.isDenied || status.isPermanentlyDenied) {
            if (mounted) {
              ErrorHandler.showError(
                context,
                'Notification permission is required for screen sharing. Please enable it in app settings.',
                title: 'Permission Required',
              );
            }
            return;
          }
        } catch (e) {
          print('[HOST] Error requesting notification permission: $e');
          // Continue anyway - might work on older Android versions
        }
      }

      // Retrieve or generate static connection ID
      final prefs = await SharedPreferences.getInstance();
      String? storedId = prefs.getString('static_connection_id');

      if (storedId == null) {
        final uuid = const Uuid();
        storedId = uuid.v4().substring(0, 8).toUpperCase();
        await prefs.setString('static_connection_id', storedId);
        print('[HOST] Generated new static connection ID: $storedId');
      } else {
        print('[HOST] Loaded existing static connection ID: $storedId');
      }

      _connectionId = storedId;

      _connectionId = storedId;

      // Show connection ID immediately (before screen capture)
      setState(() {
        _isSharing = true;
      });

      // Clear any old signaling data from previous sessions
      // This is CRITICAL for static IDs to prevent "ended" status loops
      if (_connectionId != null) {
        await FirebaseSignalingService.resetConnection(_connectionId!);
      }

      // Set connection ID and initialize signaling
      // Initialize WebRTC first so PeerConnection is ready for any immediate signals
      await _webrtcService.initialize();
      await _webrtcService.setConnectionId(_connectionId!, isHost: true);

      // Status listening is now handled by WebRTCService callback initialization
      // This prevents conflicting listeners on the same StreamController

      // Ensure renderer is initialized and not disposed
      if (_localRenderer == null) {
        await _initRenderer();
      } else {
        // Reinitialize renderer to ensure it's fresh
        try {
          await _localRenderer!.dispose();
        } catch (e) {
          // Already disposed, ignore
        }
        _localRenderer = null;
        await _initRenderer();
      }

      // Start screen capture
      _localStream = await _webrtcService.startScreenCapture();

      // Minimal delay for stream to be ready
      await Future.delayed(const Duration(milliseconds: 100));

      // Check if stream has video tracks
      if (_localStream == null || _localStream!.getVideoTracks().isEmpty) {
        throw Exception('Screen capture stream has no video tracks');
      }

      // Check if renderer is still valid before setting srcObject
      if (_localRenderer != null && mounted) {
        try {
          // Set srcObject and wait for it to initialize
          _localRenderer!.srcObject = _localStream;
          // Minimal delay
          await Future.delayed(const Duration(milliseconds: 50));

          // Force a rebuild to show the video
          if (mounted) {
            setState(() {});
          }
        } catch (e) {
          // Renderer might be disposed, reinitialize
          await _initRenderer();
          _localRenderer!.srcObject = _localStream;
          await Future.delayed(const Duration(milliseconds: 50));
          if (mounted) {
            setState(() {});
          }
        }
      }

      // Create data channel for remote control
      await _webrtcService.createDataChannel('control');

      // Set initial remote control state in Firebase
      if (_connectionId != null) {
        await FirebaseSignalingService.setRemoteControlEnabled(
          _connectionId!,
          _allowRemoteControl,
        );
      }

      // Create offer
      await _webrtcService.createOffer();

      setState(() {
        _isSharing = true;
      });

      // Enable Wakelock to prevent device from sleeping
      await WakelockPlus.enable();
      print('[HOST] Wakelock enabled');

      // Connection will be established automatically through signaling
      // No need to show dialog - connection ID is already displayed on screen
    } catch (e) {
      // Disable Wakelock if start fails
      await WakelockPlus.disable();

      setState(() {
        _isSharing = false;
        _connectionId = null;
      });
      ErrorHandler.showError(context, e, title: 'Failed to Start Sharing');
    }
  }

  Future<void> _stopSharing({bool isError = false}) async {
    try {
      _isStopping = true;

      // Update status to 'ended' before destroying everything (if not error)
      if (!isError && _connectionId != null) {
        try {
          await FirebaseSignalingService.updateStatus(_connectionId!, 'ended');
        } catch (e) {
          print('[HOST] Error updating status: $e');
        }
      }

      await _webrtcService.dispose();
      _localStream?.dispose();
      _localStream = null;

      // Clear the renderer's srcObject AFTER stopping the stream
      // This prevents ANRs where setVideoTrack(null) hangs on an active stream
      if (_localRenderer != null) {
        try {
          _localRenderer!.srcObject = null;
        } catch (e) {
          // Renderer might already be disposed
        }
      }

      // Dispose renderer
      if (_localRenderer != null) {
        try {
          await _localRenderer!.dispose();
        } catch (e) {
          // Already disposed
        }
        _localRenderer = null;
      }

      setState(() {
        _isSharing = false;
        _connectionId = null;
        _isStopping = false;
      });

      // Disable Wakelock
      await WakelockPlus.disable();
      print('[HOST] Wakelock disabled');

      // Reinitialize renderer for next use
      await _initRenderer();
      if (mounted) {
        ErrorHandler.showSuccess(context, 'Screen sharing stopped');
      }
    } catch (e) {
      ErrorHandler.showError(context, e, title: 'Error stopping sharing');
    }
  }

  @override
  void dispose() {
    try {
      _localRenderer?.srcObject = null;
    } catch (e) {
      // Ignore
    }
    _webrtcService.dispose();
    _localStream?.dispose();
    _localRenderer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isTablet = screenWidth > 600;
    final padding = isTablet ? 32.0 : 20.0;
    
    return Scaffold(
      appBar: AppBar(
        title: const Text('📱 Host Mode'),
        backgroundColor: Colors.blue.shade700,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.blue.shade50, Colors.white],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // For tablets, use centered layout with max width
            if (isTablet) {
              return Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 900),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(padding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                elevation: 3,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Colors.white, Colors.blue.shade50],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade100,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.screen_share,
                                color: Colors.blue,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                'Share Your Screen',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Click "Start Sharing" to generate your connection ID. Share the ID with the person who wants to connect.',
                          style: TextStyle(
                            color: Colors.grey.shade700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 20),
                        // Remote Control Toggle - Available on all platforms
                        ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                '🎮 Allow Remote Control',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                _allowRemoteControl ? 'Enabled' : 'Disabled',
                                style: TextStyle(
                                  color: _allowRemoteControl
                                      ? Colors.green.shade700
                                      : Colors.grey.shade600,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              value: _allowRemoteControl,
                              onChanged: (value) async {
                                HapticFeedback.lightImpact();
                                setState(() {
                                  _allowRemoteControl = value;
                                });
                                // Update Firebase with remote control setting
                                if (_connectionId != null) {
                                  await FirebaseSignalingService.setRemoteControlEnabled(
                                    _connectionId!,
                                    value,
                                  );
                                }
                                // Check accessibility service when enabling remote control (Android only)
                                if (value &&
                                    !kIsWeb &&
                                    defaultTargetPlatform ==
                                        TargetPlatform.android) {
                                  await _checkAccessibilityService();
                                }
                                // For web, show info about browser limitations
                                if (value && kIsWeb && mounted) {
                                  ErrorHandler.showInfo(
                                    context,
                                    'Web remote control uses JavaScript. It works best on the same page you\'re sharing.',
                                    duration: const Duration(seconds: 4),
                                  );
                                }
                              },
                            ),
                          ),
                          if (_allowRemoteControl) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.orange.shade50,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.orange.shade200,
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    color: Colors.orange.shade700,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Only enable remote control for people you trust. They will be able to click and interact with your screen.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.orange.shade900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                        // Web Platform Info - Remote control available with limitations
                        if (kIsWeb) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.blue.shade200,
                                width: 1,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  color: Colors.blue.shade700,
                                  size: 24,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Web Remote Control',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.blue.shade900,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Remote control is available on web using JavaScript. It works best when sharing the same page/tab. Browser security may limit functionality on some websites.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.blue.shade800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        // Connection ID Display - Show as soon as it's generated
                        if (_connectionId != null) ...[
                          const SizedBox(height: 20),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade600,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.blue.shade300.withOpacity(0.3),
                                  blurRadius: 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(
                                        Icons.link,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    const Text(
                                      'Connection ID',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _connectionId!,
                                          style: TextStyle(
                                            fontSize: 28,
                                            fontWeight: FontWeight.bold,
                                            letterSpacing: 3,
                                            color: Colors.blue.shade800,
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                      ),
                                      Material(
                                        color: Colors.blue.shade100,
                                        borderRadius: BorderRadius.circular(8),
                                        child: InkWell(
                                          onTap: () {
                                            HapticFeedback.lightImpact();
                                            Clipboard.setData(
                                              ClipboardData(
                                                text: _connectionId!,
                                              ),
                                            );
                                            ErrorHandler.showSuccess(
                                              context,
                                              'Connection ID copied to clipboard!',
                                            );
                                          },
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          child: const Padding(
                                            padding: EdgeInsets.all(10),
                                            child: Icon(
                                              Icons.copy,
                                              color: Colors.blue,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Share this ID with the viewer to connect',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white.withOpacity(0.9),
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const SizedBox(height: 20),
              Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      colors: _isSharing
                          ? [Colors.red.shade600, Colors.red.shade800]
                          : [Colors.blue.shade600, Colors.blue.shade800],
                    ),
                  ),
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      if (_isSharing) {
                        _stopSharing(isError: false);
                      } else {
                        _startSharing();
                      }
                    },
                    icon: Icon(_isSharing ? Icons.stop : Icons.play_arrow),
                    label: Text(
                      _isSharing ? '⏹️ Stop Sharing' : '🚀 Start Sharing',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
              // if (_isSharing && _localRenderer != null && _localStream != null) ...[
              //   const SizedBox(height: 20),
              //   Card(
              //     elevation: 3,
              //     shape: RoundedRectangleBorder(
              //       borderRadius: BorderRadius.circular(16),
              //     ),
              //     child: ClipRRect(
              //       borderRadius: BorderRadius.circular(16),
              //       child: Column(
              //         children: [
              //           Container(
              //             padding: const EdgeInsets.all(12),
              //             color: Colors.grey.shade100,
              //             child: const Row(
              //               children: [
              //                 Icon(Icons.videocam, size: 20),
              //                 SizedBox(width: 8),
              //                 Text(
              //                   'Your Screen',
              //                   style: TextStyle(
              //                     fontWeight: FontWeight.bold,
              //                     fontSize: 16,
              //                   ),
              //                 ),
              //               ],
              //             ),
              //           ),
              //           SizedBox(
              //             height: 250,
              //             child: RTCVideoView(
              //               _localRenderer!,
              //               mirror: false,
              //               objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
              //             ),
              //           ),
              //         ],
              //       ),
              //     ),
              //   ),
              // ],
              if (_isSharing && _localStream != null) ...[
                const SizedBox(height: 20),
                Card(
                  elevation: 3,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.gamepad,
                              color: _allowRemoteControl
                                  ? Colors.green.shade700
                                  : Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Remote Control Status',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: _allowRemoteControl
                                ? Colors.green.shade50
                                : Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _allowRemoteControl
                                  ? Colors.green.shade300
                                  : Colors.grey.shade300,
                              width: 2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _allowRemoteControl
                                    ? Icons.check_circle
                                    : Icons.cancel,
                                color: _allowRemoteControl
                                    ? Colors.green.shade700
                                    : Colors.grey.shade600,
                                size: 28,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _allowRemoteControl
                                      ? 'Remote control is ENABLED'
                                      : 'Remote control is DISABLED',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: _allowRemoteControl
                                        ? Colors.green.shade700
                                        : Colors.grey.shade600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        ...[
                          '• The viewer can click and tap on your screen',
                          '• You can disable control at any time using the toggle above',
                          '• All control events are simulated on your device',
                        ].map(
                          (text) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '•',
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    text,
                                    style: TextStyle(
                                      color: Colors.grey.shade700,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
                    ],
                  ),
                ),
              ),
            );
            } else {
              // For phones, use full width
              return SingleChildScrollView(
                padding: EdgeInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      elevation: 3,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Colors.white, Colors.blue.shade50],
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.blue.shade100,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(
                                      Icons.screen_share,
                                      color: Colors.blue,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Expanded(
                                    child: Text(
                                      'Share Your Screen',
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Click "Start Sharing" to generate your connection ID. Share the ID with the person who wants to connect.',
                                style: TextStyle(
                                  color: Colors.grey.shade700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 20),
                              // Remote Control Toggle - Available on all platforms
                              ...[
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      '🎮 Allow Remote Control',
                                      style: TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: Text(
                                      _allowRemoteControl ? 'Enabled' : 'Disabled',
                                      style: TextStyle(
                                        color: _allowRemoteControl
                                            ? Colors.green.shade700
                                            : Colors.grey.shade600,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    value: _allowRemoteControl,
                                    onChanged: (value) async {
                                      HapticFeedback.lightImpact();
                                      setState(() {
                                        _allowRemoteControl = value;
                                      });
                                      // Update Firebase with remote control setting
                                      if (_connectionId != null) {
                                        await FirebaseSignalingService.setRemoteControlEnabled(
                                          _connectionId!,
                                          value,
                                        );
                                      }
                                      // Check accessibility service when enabling remote control (Android only)
                                      if (value &&
                                          !kIsWeb &&
                                          defaultTargetPlatform ==
                                              TargetPlatform.android) {
                                        await _checkAccessibilityService();
                                      }
                                      // For web, show info about browser limitations
                                      if (value && kIsWeb && mounted) {
                                        ErrorHandler.showInfo(
                                          context,
                                          'Web remote control uses JavaScript. It works best on the same page you\'re sharing.',
                                          duration: const Duration(seconds: 4),
                                        );
                                      }
                                    },
                                  ),
                                ),
                                if (_allowRemoteControl) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.shade50,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: Colors.orange.shade200,
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.warning_amber_rounded,
                                          color: Colors.orange.shade700,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Only enable remote control for people you trust. They will be able to click and interact with your screen.',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.orange.shade900,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                              // Web Platform Info - Remote control available with limitations
                              if (kIsWeb) ...[
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: Colors.blue.shade200,
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        Icons.info_outline,
                                        color: Colors.blue.shade700,
                                        size: 24,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Web Remote Control',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.blue.shade900,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'Remote control is available on web using JavaScript. It works best when sharing the same page/tab. Browser security may limit functionality on some websites.',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: Colors.blue.shade800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              // Connection ID Display - Show as soon as it's generated
                              if (_connectionId != null) ...[
                                const SizedBox(height: 20),
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade600,
                                    borderRadius: BorderRadius.circular(12),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.blue.shade300.withOpacity(0.3),
                                        blurRadius: 8,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: Colors.white.withOpacity(0.2),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: const Icon(
                                              Icons.link,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          const Text(
                                            'Connection ID',
                                            style: TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Container(
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                _connectionId!,
                                                style: TextStyle(
                                                  fontSize: 28,
                                                  fontWeight: FontWeight.bold,
                                                  letterSpacing: 3,
                                                  color: Colors.blue.shade800,
                                                  fontFamily: 'monospace',
                                                ),
                                              ),
                                            ),
                                            Material(
                                              color: Colors.blue.shade100,
                                              borderRadius: BorderRadius.circular(8),
                                              child: InkWell(
                                                onTap: () {
                                                  HapticFeedback.lightImpact();
                                                  Clipboard.setData(
                                                    ClipboardData(
                                                      text: _connectionId!,
                                                    ),
                                                  );
                                                  ErrorHandler.showSuccess(
                                                    context,
                                                    'Connection ID copied to clipboard!',
                                                  );
                                                },
                                                borderRadius: BorderRadius.circular(
                                                  8,
                                                ),
                                                child: const Padding(
                                                  padding: EdgeInsets.all(10),
                                                  child: Icon(
                                                    Icons.copy,
                                                    color: Colors.blue,
                                                    size: 20,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Share this ID with the viewer to connect',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.white.withOpacity(0.9),
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const SizedBox(height: 20),
                    Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: LinearGradient(
                            colors: _isSharing
                                ? [Colors.red.shade600, Colors.red.shade800]
                                : [Colors.blue.shade600, Colors.blue.shade800],
                          ),
                        ),
                        child: ElevatedButton.icon(
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            if (_isSharing) {
                              _stopSharing(isError: false);
                            } else {
                              _startSharing();
                            }
                          },
                          icon: Icon(_isSharing ? Icons.stop : Icons.play_arrow),
                          label: Text(
                            _isSharing ? '⏹️ Stop Sharing' : '🚀 Start Sharing',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_isSharing && _localStream != null) ...[
                      const SizedBox(height: 20),
                      Card(
                        elevation: 3,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.gamepad,
                                    color: _allowRemoteControl
                                        ? Colors.green.shade700
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Remote Control Status',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: _allowRemoteControl
                                      ? Colors.green.shade50
                                      : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: _allowRemoteControl
                                        ? Colors.green.shade300
                                        : Colors.grey.shade300,
                                    width: 2,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _allowRemoteControl
                                          ? Icons.check_circle
                                          : Icons.cancel,
                                      color: _allowRemoteControl
                                          ? Colors.green.shade700
                                          : Colors.grey.shade600,
                                      size: 28,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _allowRemoteControl
                                            ? 'Remote control is ENABLED'
                                            : 'Remote control is DISABLED',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                          color: _allowRemoteControl
                                              ? Colors.green.shade700
                                              : Colors.grey.shade600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              ...[
                                '• The viewer can click and tap on your screen',
                                '• You can disable control at any time using the toggle above',
                                '• All control events are simulated on your device',
                              ].map(
                                (text) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '•',
                                        style: TextStyle(
                                          color: Colors.grey.shade600,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          text,
                                          style: TextStyle(
                                            color: Colors.grey.shade700,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }
          },
        ),
      ),
    );
  }
}
