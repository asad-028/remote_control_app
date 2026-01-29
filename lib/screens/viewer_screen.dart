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
              if (_remoteRenderer!.srcObject != null && _remoteRenderer!.srcObject?.id != stream.id) {
                print('[VIEWER] Clearing old srcObject before setting new stream');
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
    final padding = isTablet ? 32.0 : 20.0;
    
    return Scaffold(
      appBar: AppBar(
        title: const Text('💻 Viewer Mode'),
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.green.shade50, Colors.white],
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
                      colors: [Colors.white, Colors.green.shade50],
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
                                color: Colors.green.shade100,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.desktop_windows,
                                color: Colors.green,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                'Connect to Remote Device',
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
                          'Get the connection ID from the host device. Enter the ID below and click "Connect".',
                          style: TextStyle(
                            color: Colors.grey.shade700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _connectionIdController,
                          decoration: InputDecoration(
                            labelText: 'Connection ID',
                            hintText: 'Enter connection ID',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            prefixIcon: const Icon(Icons.link),
                            filled: true,
                            fillColor: Colors.grey.shade50,
                          ),
                          enabled: !_isConnected,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      colors: _isConnecting
                          ? [Colors.orange.shade600, Colors.orange.shade800]
                          : _isConnected
                          ? [Colors.red.shade600, Colors.red.shade800]
                          : [Colors.green.shade600, Colors.green.shade800],
                    ),
                  ),
                  child: ElevatedButton.icon(
                    onPressed: _isConnecting
                        ? null
                        : () {
                            HapticFeedback.mediumImpact();
                            if (_isConnected) {
                              _disconnect(isError: false);
                            } else {
                              _connect();
                            }
                          },
                    icon: Icon(
                      _isConnecting
                          ? Icons.hourglass_empty
                          : _isConnected
                          ? Icons.stop
                          : Icons.link,
                    ),
                    label: Text(
                      _isConnecting
                          ? '⏳ Connecting...'
                          : _isConnected
                          ? '⏹️ Disconnect'
                          : '🔗 Connect',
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
              // Show connecting message if connecting or connected but no stream yet
              if ((_isConnecting || _isConnected) &&
                  (_remoteStream == null ||
                      _remoteRenderer?.srcObject == null)) ...[
                const SizedBox(height: 20),
                Card(
                  elevation: 3,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          'Waiting for host to start sharing...',
                          style: TextStyle(
                            color: Colors.grey.shade700,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_isConnected &&
                  _remoteRenderer != null &&
                  _remoteStream != null &&
                  _remoteRenderer!.srcObject != null) ...[
                const SizedBox(height: 20),
                Card(
                  elevation: 3,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.green.shade600,
                                Colors.green.shade800,
                              ],
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.videocam,
                                size: 20,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'Remote Screen',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: Colors.white,
                                ),
                              ),
                              const Spacer(),
                              Material(
                                color: Colors.white.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (context) =>
                                            FullscreenRemoteControl(
                                              renderer: _remoteRenderer!,
                                              webrtcService: _webrtcService,
                                              remoteControlEnabled:
                                                  _remoteControlEnabled,
                                            ),
                                      ),
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.fullscreen,
                                          color: Colors.white,
                                          size: 18,
                                        ),
                                        SizedBox(width: 4),
                                        Text(
                                          'Fullscreen',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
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
                              // Tablets: use 60% of screen height, min 400, max 600
                              videoHeight = (screenHeight * 0.6).clamp(400.0, 600.0);
                            } else if (isLandscape) {
                              // Landscape phones: use 70% of screen height
                              videoHeight = (screenHeight * 0.7).clamp(250.0, 400.0);
                            } else {
                              // Portrait phones: use 50% of screen height
                              videoHeight = (screenHeight * 0.5).clamp(300.0, 450.0);
                            }
                            
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (details) {
                                _handleRemoteControl(details);
                              },
                              onPanStart: (details) {
                                // Track drag start
                              },
                              onPanUpdate: (details) {
                                _handleRemoteDrag(details);
                              },
                              onPanEnd: (details) {
                                // Drag ended
                              },
                              child: Container(
                                key: _videoContainerKey,
                                height: videoHeight,
                                width: double.infinity,
                                color: Colors.black,
                                child:
                                    _remoteRenderer != null &&
                                        _remoteRenderer!.srcObject != null
                                    ? RTCVideoView(
                                        _remoteRenderer!,
                                        mirror: false,
                                        objectFit: RTCVideoViewObjectFit
                                            .RTCVideoViewObjectFitContain,
                                      )
                                    : const Center(
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                        ),
                                      ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                if (_remoteControlEnabled) ...[
                  const SizedBox(height: 20),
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
                          colors: [Colors.green.shade50, Colors.white],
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
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade100,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.gamepad,
                                    color: Colors.green,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Text(
                                  'Remote Control Active',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            ...[
                              '• Click: Click anywhere on the video to simulate a tap',
                              '• Drag: Click and drag to simulate swipe gestures',
                              '• Scroll: Use mouse wheel to scroll on the remote device',
                              '• Right-click: Simulates a long press',
                            ].map(
                              (text) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '•',
                                      style: TextStyle(
                                        color: Colors.green.shade700,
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
                  ),
                ],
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
                            colors: [Colors.white, Colors.green.shade50],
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
                                      color: Colors.green.shade100,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(
                                      Icons.desktop_windows,
                                      color: Colors.green,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Expanded(
                                    child: Text(
                                      'Connect to Remote Device',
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
                                'Get the connection ID from the host device. Enter the ID below and click "Connect".',
                                style: TextStyle(
                                  color: Colors.grey.shade700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 20),
                              TextField(
                                controller: _connectionIdController,
                                decoration: InputDecoration(
                                  labelText: 'Connection ID',
                                  hintText: 'Enter connection ID',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  prefixIcon: const Icon(Icons.link),
                                  filled: true,
                                  fillColor: Colors.grey.shade50,
                                ),
                                enabled: !_isConnected,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: LinearGradient(
                            colors: _isConnecting
                                ? [Colors.orange.shade600, Colors.orange.shade800]
                                : _isConnected
                                ? [Colors.red.shade600, Colors.red.shade800]
                                : [Colors.green.shade600, Colors.green.shade800],
                          ),
                        ),
                        child: ElevatedButton.icon(
                          onPressed: _isConnecting
                              ? null
                              : () {
                                  HapticFeedback.mediumImpact();
                                  if (_isConnected) {
                                    _disconnect(isError: false);
                                  } else {
                                    _connect();
                                  }
                                },
                          icon: Icon(
                            _isConnecting
                                ? Icons.hourglass_empty
                                : _isConnected
                                ? Icons.stop
                                : Icons.link,
                          ),
                          label: Text(
                            _isConnecting
                                ? '⏳ Connecting...'
                                : _isConnected
                                ? '⏹️ Disconnect'
                                : '🔗 Connect',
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
                    // Show connecting message if connecting or connected but no stream yet
                    if ((_isConnecting || _isConnected) &&
                        (_remoteStream == null ||
                            _remoteRenderer?.srcObject == null)) ...[
                      const SizedBox(height: 20),
                      Card(
                        elevation: 3,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20.0),
                          child: Column(
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 16),
                              Text(
                                'Waiting for host to start sharing...',
                                style: TextStyle(
                                  color: Colors.grey.shade700,
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_isConnected &&
                        _remoteRenderer != null &&
                        _remoteStream != null &&
                        _remoteRenderer!.srcObject != null) ...[
                      const SizedBox(height: 20),
                      Card(
                        elevation: 3,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.green.shade600,
                                      Colors.green.shade800,
                                    ],
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.videocam,
                                      size: 20,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'Remote Screen',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const Spacer(),
                                    Material(
                                      color: Colors.white.withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(8),
                                      child: InkWell(
                                        onTap: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (context) =>
                                                  FullscreenRemoteControl(
                                                    renderer: _remoteRenderer!,
                                                    webrtcService: _webrtcService,
                                                    remoteControlEnabled:
                                                        _remoteControlEnabled,
                                                  ),
                                            ),
                                          );
                                        },
                                        borderRadius: BorderRadius.circular(8),
                                        child: const Padding(
                                          padding: EdgeInsets.all(8),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.fullscreen,
                                                color: Colors.white,
                                                size: 18,
                                              ),
                                              SizedBox(width: 4),
                                              Text(
                                                'Fullscreen',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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
                                    // Tablets: use 60% of screen height, min 400, max 600
                                    videoHeight = (screenHeight * 0.6).clamp(400.0, 600.0);
                                  } else if (isLandscape) {
                                    // Landscape phones: use 70% of screen height
                                    videoHeight = (screenHeight * 0.7).clamp(250.0, 400.0);
                                  } else {
                                    // Portrait phones: use 50% of screen height
                                    videoHeight = (screenHeight * 0.5).clamp(300.0, 450.0);
                                  }
                                  
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapDown: (details) {
                                      _handleRemoteControl(details);
                                    },
                                    onPanStart: (details) {
                                      // Track drag start
                                    },
                                    onPanUpdate: (details) {
                                      _handleRemoteDrag(details);
                                    },
                                    onPanEnd: (details) {
                                      // Drag ended
                                    },
                                    child: Container(
                                      key: _videoContainerKey,
                                      height: videoHeight,
                                      width: double.infinity,
                                      color: Colors.black,
                                      child:
                                          _remoteRenderer != null &&
                                              _remoteRenderer!.srcObject != null
                                          ? RTCVideoView(
                                              _remoteRenderer!,
                                              mirror: false,
                                              objectFit: RTCVideoViewObjectFit
                                                  .RTCVideoViewObjectFitContain,
                                            )
                                          : const Center(
                                              child: CircularProgressIndicator(
                                                color: Colors.white,
                                              ),
                                            ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_remoteControlEnabled) ...[
                        const SizedBox(height: 20),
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
                                colors: [Colors.green.shade50, Colors.white],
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
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: Colors.green.shade100,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Icon(
                                          Icons.gamepad,
                                          color: Colors.green,
                                          size: 24,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      const Text(
                                        'Remote Control Active',
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.green,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  ...[
                                    '• Click: Click anywhere on the video to simulate a tap',
                                    '• Drag: Click and drag to simulate swipe gestures',
                                    '• Scroll: Use mouse wheel to scroll on the remote device',
                                    '• Right-click: Simulates a long press',
                                  ].map(
                                    (text) => Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '•',
                                            style: TextStyle(
                                              color: Colors.green.shade700,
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
                        ),
                      ],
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
