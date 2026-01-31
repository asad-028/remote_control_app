import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../services/firebase_signaling_service.dart'
    show FirebaseSignalingService, ConnectionIdStatus;
import '../services/webrtc_service.dart';
import '../utils/error_handler.dart';
import 'fullscreen_remote_control.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key});

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  late final WebRTCService _webrtcService;
  final TextEditingController _connectionIdController = TextEditingController();
  bool _isConnected = false;
  bool _isConnecting = false;
  MediaStream? _remoteStream;
  RTCVideoRenderer? _remoteRenderer;
  bool _remoteControlEnabled = false;
  Timer? _connectionTimeout;
  bool _isDisconnecting = false;
  final GlobalKey _videoContainerKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _webrtcService = WebRTCService(
      onRemoteStream: (stream) async {
        print(
          '[VIEWER] Remote stream received: ${stream.id}, tracks: ${stream.getVideoTracks().length}',
        );
        if (mounted) {
          // Cancel connection timeout
          _connectionTimeout?.cancel();
          _connectionTimeout = null;

          // Ensure renderer is initialized
          if (_remoteRenderer == null) {
            print('[VIEWER] Initializing renderer...');
            await _initRenderer();
          }

          // Minimal delay for stream to be ready
          await Future.delayed(const Duration(milliseconds: 100));

          // Set the renderer srcObject
          if (_remoteRenderer != null && mounted) {
            try {
              if (_remoteRenderer!.srcObject != null &&
                  _remoteRenderer!.srcObject?.id != stream.id) {
                print(
                  '[VIEWER] Clearing old srcObject before setting new stream',
                );
                _remoteRenderer!.srcObject = null;
              }

              print('[VIEWER] Setting remote renderer srcObject');
              _remoteRenderer!.srcObject = stream;
              // Minimal delay for renderer to initialize
              await Future.delayed(const Duration(milliseconds: 100));
              if (mounted) {
                setState(() {
                  _remoteStream = stream;
                  _isConnected = true;
                  _isConnecting = false;
                });
                print(
                  '[VIEWER] Remote stream set successfully - Connection established!',
                );

                // Update status to connected
                if (_connectionIdController.text.isNotEmpty) {
                  await FirebaseSignalingService.updateStatus(
                    _connectionIdController.text.trim().toUpperCase(),
                    'connected',
                  );
                }

                // Show success message
                if (mounted) {
                  ErrorHandler.showSuccess(context, 'Connected successfully!');
                }
              }
            } catch (e) {
              print('[VIEWER] Error setting remote renderer: $e');
              // Try to reinitialize renderer
              try {
                await _remoteRenderer!.dispose();
              } catch (_) {}
              await _initRenderer();
              if (mounted && _remoteRenderer != null) {
                _remoteRenderer!.srcObject = stream;
                await Future.delayed(const Duration(milliseconds: 100));
                if (mounted) {
                  setState(() {
                    _remoteStream = stream;
                    _isConnected = true;
                    _isConnecting = false;
                  });
                  // Update status to connected
                  if (_connectionIdController.text.isNotEmpty) {
                    await FirebaseSignalingService.updateStatus(
                      _connectionIdController.text.trim().toUpperCase(),
                      'connected',
                    );
                  }
                  if (mounted) {
                    ErrorHandler.showSuccess(
                      context,
                      'Connected successfully!',
                    );
                  }
                }
              }
            }
          } else {
            // Renderer not ready, initialize it
            print('[VIEWER] Renderer not ready, initializing...');
            await _initRenderer();
            if (mounted && _remoteRenderer != null) {
              _remoteRenderer!.srcObject = stream;
              await Future.delayed(const Duration(milliseconds: 100));
              if (mounted) {
                setState(() {
                  _remoteStream = stream;
                  _isConnected = true;
                  _isConnecting = false;
                });
                // Update status to connected
                if (_connectionIdController.text.isNotEmpty) {
                  await FirebaseSignalingService.updateStatus(
                    _connectionIdController.text.trim().toUpperCase(),
                    'connected',
                  );
                }
                if (mounted) {
                  ErrorHandler.showSuccess(context, 'Connected successfully!');
                }
              }
            }
          }
        }
      },
      onConnectionStateChange: (state) {
        if (state ==
                RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          if (!_isDisconnecting && _isConnected && mounted) {
            _disconnect(isError: true);
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) => AlertDialog(
                title: const Text('Connection Lost'),
                content: const Text(
                  'The connection to the host has been lost.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('OK'),
                  ),
                ],
              ),
            );
          }
        }
      },
    );
    _initRenderer();
  }

  Future<void> _initRenderer() async {
    _remoteRenderer = RTCVideoRenderer();
    await _remoteRenderer!.initialize();
    _remoteRenderer!.onResize = () {
      if (mounted) {
        setState(() {
          // Trigger rebuild to update video dimensions
          print(
            '[VIEWER] Video resized: ${_remoteRenderer!.videoWidth}x${_remoteRenderer!.videoHeight}',
          );
        });
      }
    };
  }

  Future<void> _connect() async {
    if (_connectionIdController.text.isEmpty) {
      ErrorHandler.showError(context, 'Please enter a connection ID');
      return;
    }

    try {
      final connectionId = _connectionIdController.text.trim().toUpperCase();
      print('[VIEWER] Checking connection ID: $connectionId');

      setState(() {
        _isConnecting = true;
        _isDisconnecting = false;
        _isConnected = false;
      });

      // Check if connection ID is valid
      final status = await FirebaseSignalingService.checkConnectionId(
        connectionId,
      );

      if (status == ConnectionIdStatus.invalid) {
        setState(() {
          _isConnecting = false;
        });
        ErrorHandler.showError(
          context,
          'Invalid Connection ID. Please check and try again.',
        );
        return;
      }

      if (status == ConnectionIdStatus.busy) {
        setState(() {
          _isConnecting = false;
        });
        ErrorHandler.showError(
          context,
          'This connection is already in use by another viewer.',
        );
        return;
      }

      print('[VIEWER] Connection ID valid, starting connection...');

      setState(() {
        _isConnecting = true;
        _isConnected = false;
      });

      // Set connection ID and initialize signaling
      print('[VIEWER] Setting connection ID and initializing signaling...');
      _webrtcService.setConnectionId(connectionId, isHost: false);
      await _webrtcService.initialize();
      print('[VIEWER] WebRTC service initialized');

      // Don't create data channel here - wait for host to create it
      // The data channel will be received via onDataChannel callback

      // Listen for remote control setting and status from host
      FirebaseSignalingService.listen(connectionId).listen((event) {
        print('[VIEWER] Signaling event received: ${event['type']}');
        if (event['type'] == 'remoteControl' && mounted) {
          setState(() {
            _remoteControlEnabled = event['data'] as bool;
          });
          print('[VIEWER] Remote control enabled: $_remoteControlEnabled');
        } else if (event['type'] == 'status' && mounted) {
          final status = event['data'] as String;
          if ((status == 'disconnected' || status == 'ended') &&
              _isConnected &&
              !_isDisconnecting) {
            // Host disconnected
            _disconnect(isError: true);
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) => AlertDialog(
                title: const Text('Connection Ended'),
                content: const Text('The host has ended the session.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('OK'),
                  ),
                ],
              ),
            );
          }
        }
      });

      // Set connection timeout (30 seconds)
      _connectionTimeout?.cancel();
      _connectionTimeout = Timer(const Duration(seconds: 30), () {
        if (mounted && _isConnecting && !_isConnected) {
          print('[VIEWER] Connection timeout - no stream received');
          setState(() {
            _isConnecting = false;
          });
          ErrorHandler.showError(
            context,
            'Connection timeout. Please check:\n1. The connection ID is correct\n2. The host has started sharing\n3. Both devices are connected to the internet',
            title: 'Connection Timeout',
          );
        }
      });

      ErrorHandler.showInfo(
        context,
        'Connecting... Please wait for the host to start sharing.',
        duration: const Duration(seconds: 5),
      );
    } catch (e) {
      print('[VIEWER] Connection error: $e');
      setState(() {
        _isConnecting = false;
      });
      _connectionTimeout?.cancel();
      ErrorHandler.showError(context, e, title: 'Connection Failed');
    }
  }

  Future<void> _disconnect({bool isError = false}) async {
    try {
      print('[VIEWER] Disconnecting... (isError: $isError)');
      _isDisconnecting = true;
      _connectionTimeout?.cancel();
      _connectionTimeout = null;

      // Update status if it was a graceful disconnect
      if (!isError && _isConnected && _connectionIdController.text.isNotEmpty) {
        try {
          await FirebaseSignalingService.updateStatus(
            _connectionIdController.text.trim().toUpperCase(),
            'ended',
          );
        } catch (e) {
          print('[VIEWER] Error updating status: $e');
        }
      }

      // Clear renderer srcObject first
      if (_remoteRenderer != null) {
        try {
          _remoteRenderer!.srcObject = null;
        } catch (e) {
          print('[VIEWER] Error clearing renderer srcObject: $e');
        }
      }

      await _webrtcService.dispose();
      _remoteStream?.dispose();
      _remoteStream = null;

      // Dispose renderer
      if (_remoteRenderer != null) {
        try {
          await _remoteRenderer!.dispose();
        } catch (e) {
          print('[VIEWER] Error disposing renderer: $e');
        }
        _remoteRenderer = null;
      }

      setState(() {
        _isConnected = false;
        _isConnecting = false;
        _isDisconnecting = false;
      });

      // Reinitialize renderer for next use
      await _initRenderer();
      print('[VIEWER] Disconnected successfully');
    } catch (e) {
      print('[VIEWER] Error disconnecting: $e');
    }
  }

  void _handleRemoteControl(TapDownDetails details) {
    if (!_remoteControlEnabled || _remoteStream == null) return;

    // Get the RenderBox of the video container using the GlobalKey
    final renderBox =
        _videoContainerKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      print('[VIEWER] Error: Could not find video container RenderBox');
      return;
    }

    // Get the actual size of the video container
    final containerSize = renderBox.size;

    // Get video dimensions
    double? videoWidth;
    double? videoHeight;

    if (_remoteRenderer != null &&
        _remoteRenderer!.videoWidth > 0 &&
        _remoteRenderer!.videoHeight > 0) {
      videoWidth = _remoteRenderer!.videoWidth.toDouble();
      videoHeight = _remoteRenderer!.videoHeight.toDouble();
    } else {
      final videoTrack = _remoteStream?.getVideoTracks().firstOrNull;
      if (videoTrack != null) {
        final settings = videoTrack.getSettings();
        videoWidth = (settings['width'] as num?)?.toDouble();
        videoHeight = (settings['height'] as num?)?.toDouble();
      }
    }

    double relativeX;
    double relativeY;

    if (videoWidth != null &&
        videoHeight != null &&
        videoWidth > 0 &&
        videoHeight > 0) {
      // Calculate actual video display area considering aspect ratio (objectFit: contain)
      final videoAspectRatio = videoWidth / videoHeight;
      final containerAspectRatio = containerSize.width / containerSize.height;

      double displayWidth;
      double displayHeight;
      double leftOffset;
      double topOffset;

      if (videoAspectRatio > containerAspectRatio) {
        // Video is wider than container: Fit Width, black bars on Top/Bottom
        displayWidth = containerSize.width;
        displayHeight = containerSize.width / videoAspectRatio;
        leftOffset = 0;
        topOffset = (containerSize.height - displayHeight) / 2;
      } else {
        // Video is taller than container: Fit Height, black bars on Left/Right
        displayHeight = containerSize.height;
        displayWidth = containerSize.height * videoAspectRatio;
        topOffset = 0;
        leftOffset = (containerSize.width - displayWidth) / 2;
      }

      final localX = details.localPosition.dx;
      final localY = details.localPosition.dy;

      // Check if tap is inside the video area (not in black bars)
      if (localX < leftOffset ||
          localX > leftOffset + displayWidth ||
          localY < topOffset ||
          localY > topOffset + displayHeight) {
        print('[VIEWER] Tap detected in black bars - ignoring');
        return;
      }

      // Calculate relative coordinates based on the actual video display area
      relativeX = (localX - leftOffset) / displayWidth;
      relativeY = (localY - topOffset) / displayHeight;
    } else {
      // Fallback if video dimensions are not available
      relativeX = details.localPosition.dx / containerSize.width;
      relativeY = details.localPosition.dy / containerSize.height;
      print(
        '[VIEWER] Video dimensions missing, using container relative: ($relativeX, $relativeY)',
      );
    }

    // Clamp coordinates to be safe 0.0-1.0
    relativeX = relativeX.clamp(0.0, 1.0);
    relativeY = relativeY.clamp(0.0, 1.0);

    print(
      '[VIEWER] Tap at position: (${details.localPosition.dx}, ${details.localPosition.dy}), container: ${containerSize.width}x${containerSize.height}, relative: ($relativeX, $relativeY)',
    );

    // Send control event to host via data channel
    _webrtcService.sendControlEvent({
      'type': 'tap',
      'x': relativeX,
      'y': relativeY,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _handleRemoteDrag(DragUpdateDetails details) {
    if (!_remoteControlEnabled || _remoteStream == null) return;

    // Get the RenderBox of the video container using the GlobalKey
    final renderBox =
        _videoContainerKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      return;
    }

    // Get the actual size of the video container
    final containerSize = renderBox.size;

    // Get video dimensions
    double? videoWidth;
    double? videoHeight;

    if (_remoteRenderer != null &&
        _remoteRenderer!.videoWidth > 0 &&
        _remoteRenderer!.videoHeight > 0) {
      videoWidth = _remoteRenderer!.videoWidth.toDouble();
      videoHeight = _remoteRenderer!.videoHeight.toDouble();
    } else {
      final videoTrack = _remoteStream?.getVideoTracks().firstOrNull;
      if (videoTrack != null) {
        final settings = videoTrack.getSettings();
        videoWidth = (settings['width'] as num?)?.toDouble();
        videoHeight = (settings['height'] as num?)?.toDouble();
      }
    }

    double displayWidth = containerSize.width;
    double displayHeight = containerSize.height;
    double leftOffset = 0;
    double topOffset = 0;

    if (videoWidth != null &&
        videoHeight != null &&
        videoWidth > 0 &&
        videoHeight > 0) {
      // Calculate actual video display area considering aspect ratio (objectFit: contain)
      final videoAspectRatio = videoWidth / videoHeight;
      final containerAspectRatio = containerSize.width / containerSize.height;

      if (videoAspectRatio > containerAspectRatio) {
        // Video is wider than container: Fit Width, black bars on Top/Bottom
        displayWidth = containerSize.width;
        displayHeight = containerSize.width / videoAspectRatio;
        leftOffset = 0;
        topOffset = (containerSize.height - displayHeight) / 2;
      } else {
        // Video is taller than container: Fit Height, black bars on Left/Right
        displayHeight = containerSize.height;
        displayWidth = containerSize.height * videoAspectRatio;
        topOffset = 0;
        leftOffset = (containerSize.width - displayWidth) / 2;
      }
    }

    // Calculate relative position based on the actual video display area
    final localX = details.localPosition.dx;
    final localY = details.localPosition.dy;

    // Normalize coordinates relative to the video display area
    final x = ((localX - leftOffset) / displayWidth).clamp(0.0, 1.0);
    final y = ((localY - topOffset) / displayHeight).clamp(0.0, 1.0);

    _webrtcService.sendControlEvent({
      'type': 'drag',
      'x': x,
      'y': y,
      'deltaX': details.delta.dx / displayWidth,
      'deltaY': details.delta.dy / displayHeight,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  void dispose() {
    _connectionTimeout?.cancel();
    _webrtcService.dispose();
    _remoteRenderer?.dispose();
    _remoteStream?.dispose();
    _connectionIdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isTablet = screenWidth > 600;
    final padding = isTablet ? 32.0 : 24.0;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: CircleAvatar(
            backgroundColor: Colors.white,
            child: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.black87),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              // For tablets/desktop, center content
              if (isTablet) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: _buildContent(padding),
                  ),
                );
              } else {
                return _buildContent(padding);
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _buildContent(double padding) {
    return SingleChildScrollView(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Card
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            padding: const EdgeInsets.all(32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF), // Light blue bg
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.desktop_windows_rounded,
                        color: Color(0xFF2563EB), // Primary Blue
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 20),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Remote Connection',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1F2937),
                              letterSpacing: -0.5,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Enter connection ID to start controlling',
                            style: TextStyle(fontSize: 16, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),

                // Input Field
                TextField(
                  controller: _connectionIdController,
                  decoration: InputDecoration(
                    labelText: 'Connection ID',
                    hintText: 'e.g. A1B2C3D4',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Color(0xFF2563EB),
                        width: 2,
                      ),
                    ),
                    prefixIcon: const Icon(
                      Icons.vpn_key_rounded,
                      color: Colors.grey,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF9FAFB),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                  ),
                  enabled: !_isConnected,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.5,
                  ),
                  textCapitalization: TextCapitalization.characters,
                ),

                const SizedBox(height: 24),

                // Connect Button
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      colors: _isConnecting
                          ? [Colors.orange.shade400, Colors.orange.shade600]
                          : _isConnected
                          ? [Colors.red.shade500, Colors.red.shade700]
                          : [
                              const Color(0xFF2563EB),
                              const Color(0xFF4F46E5),
                            ], // Blue -> Indigo
                    ),
                    boxShadow: [
                      BoxShadow(
                        color:
                            (_isConnecting
                                    ? Colors.orange
                                    : (_isConnected ? Colors.red : Colors.blue))
                                .withOpacity(0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _isConnecting
                          ? null
                          : () {
                              HapticFeedback.mediumImpact();
                              if (_isConnected) {
                                _disconnect(isError: false);
                              } else {
                                _connect();
                              }
                            },
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_isConnecting)
                              const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            else
                              Icon(
                                _isConnected
                                    ? Icons.stop_circle_outlined
                                    : Icons.arrow_forward_rounded,
                                color: Colors.white,
                              ),
                            const SizedBox(width: 12),
                            Text(
                              _isConnecting
                                  ? 'Connecting...'
                                  : _isConnected
                                  ? 'End Session'
                                  : 'Connect Device',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Waiting Message
          if ((_isConnecting || _isConnected) &&
              (_remoteStream == null ||
                  _remoteRenderer?.srcObject == null)) ...[
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.orange.shade100),
              ),
              child: Column(
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    'Waiting for host to start sharing...',
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Remote Video Stream
          if (_isConnected &&
              _remoteRenderer != null &&
              _remoteStream != null &&
              _remoteRenderer!.srcObject != null) ...[
            const SizedBox(height: 24),
            Container(
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 30,
                    offset: const Offset(0, 15),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Column(
                  children: [
                    // Video Header Overlay
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade900,
                        border: Border(
                          bottom: BorderSide(
                            color: Colors.white.withOpacity(0.1),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.circle, color: Colors.red, size: 12),
                          const SizedBox(width: 8),
                          const Text(
                            'LIVE',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => FullscreenRemoteControl(
                                    renderer: _remoteRenderer!,
                                    webrtcService: _webrtcService,
                                    remoteControlEnabled: _remoteControlEnabled,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.fullscreen_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            label: const Text(
                              'Fullscreen',
                              style: TextStyle(color: Colors.white),
                            ),
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white.withOpacity(0.1),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // The Video Itself
                    LayoutBuilder(
                      builder: (context, constraints) {
                        // Responsive video container height
                        final screenHeight = MediaQuery.of(context).size.height;
                        final screenWidth = MediaQuery.of(context).size.width;
                        final isTablet = screenWidth > 600;
                        final isLandscape = screenWidth > screenHeight;

                        // Calculate responsive height
                        double videoHeight;
                        if (isTablet) {
                          videoHeight = (screenHeight * 0.6).clamp(
                            400.0,
                            600.0,
                          );
                        } else if (isLandscape) {
                          videoHeight = (screenHeight * 0.7).clamp(
                            250.0,
                            400.0,
                          );
                        } else {
                          videoHeight = (screenHeight * 0.5).clamp(
                            300.0,
                            450.0,
                          );
                        }

                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: _handleRemoteControl,
                          onPanUpdate: _handleRemoteDrag,
                          child: SizedBox(
                            key: _videoContainerKey,
                            height: videoHeight,
                            width: double.infinity,
                            child: RTCVideoView(
                              _remoteRenderer!,
                              mirror: false,
                              objectFit: RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitContain,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],

          // Remote Control Instructions
          if (_isConnected && _remoteControlEnabled) ...[
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.touch_app_rounded,
                        color: Color(0xFF2563EB),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Remote Control Active',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '• Tap on video to click\n• Drag to swipe',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
