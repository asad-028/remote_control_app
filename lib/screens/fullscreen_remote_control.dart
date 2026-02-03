import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../services/webrtc_service.dart';

class FullscreenRemoteControl extends StatefulWidget {
  final RTCVideoRenderer renderer;
  final WebRTCService webrtcService;
  final bool remoteControlEnabled;

  const FullscreenRemoteControl({
    super.key,
    required this.renderer,
    required this.webrtcService,
    required this.remoteControlEnabled,
  });

  @override
  State<FullscreenRemoteControl> createState() =>
      _FullscreenRemoteControlState();
}

class _FullscreenRemoteControlState extends State<FullscreenRemoteControl>
    with WidgetsBindingObserver {
  bool _isAppInForeground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    
    // Set fullscreen mode
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    // Enable wakelock to keep screen on and prevent sleep
    _enableWakelock();

    // Listen for resize events
    widget.renderer.onResize = () {
      if (mounted) {
        setState(() {
          print(
            '[FULLSCREEN] Video resized: ${widget.renderer.videoWidth}x${widget.renderer.videoHeight}',
          );
        });
      }
    };
  }

  Future<void> _enableWakelock() async {
    try {
      await WakelockPlus.enable();
      print('[FULLSCREEN] Wakelock enabled');
    } catch (e) {
      print('[FULLSCREEN] Error enabling wakelock: $e');
    }
  }

  Future<void> _disableWakelock() async {
    try {
      await WakelockPlus.disable();
      print('[FULLSCREEN] Wakelock disabled');
    } catch (e) {
      print('[FULLSCREEN] Error disabling wakelock: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    switch (state) {
      case AppLifecycleState.resumed:
        _isAppInForeground = true;
        print('[FULLSCREEN] App resumed - touch should work');
        // Re-enable wakelock when app comes to foreground
        _enableWakelock();
        // Ensure fullscreen mode is still active
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        break;
      case AppLifecycleState.paused:
        _isAppInForeground = false;
        print('[FULLSCREEN] App paused - touch may not work');
        break;
      case AppLifecycleState.inactive:
        print('[FULLSCREEN] App inactive');
        break;
      case AppLifecycleState.detached:
        print('[FULLSCREEN] App detached');
        break;
      case AppLifecycleState.hidden:
        _isAppInForeground = false;
        print('[FULLSCREEN] App hidden - touch may not work');
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    
    // Disable wakelock
    _disableWakelock();
    
    // Restore system UI
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }
  void _handleTap(TapDownDetails details, Size screenSize) {
    if (!widget.remoteControlEnabled) return;
    if (!_isAppInForeground) return;

    final localX = details.localPosition.dx;
    final localY = details.localPosition.dy;

    // Get video dimensions
    double? videoWidth;
    double? videoHeight;

    if (widget.renderer.videoWidth > 0 && widget.renderer.videoHeight > 0) {
      videoWidth = widget.renderer.videoWidth.toDouble();
      videoHeight = widget.renderer.videoHeight.toDouble();
    } else {
      final videoTrack = widget.renderer.srcObject?.getVideoTracks().firstOrNull;
      if (videoTrack != null) {
        final settings = videoTrack.getSettings();
        videoWidth = (settings['width'] as num?)?.toDouble();
        videoHeight = (settings['height'] as num?)?.toDouble();
      }
    }

    double relativeX;
    double relativeY;

    if (videoWidth != null && videoHeight != null && videoWidth > 0 && videoHeight > 0) {
      final padding = MediaQuery.of(context).padding;
      final viewableWidth = screenSize.width - padding.left - padding.right;
      final viewableHeight = screenSize.height - padding.top - padding.bottom;

      final videoAspectRatio = videoWidth / videoHeight;
      final containerAspectRatio = viewableWidth / viewableHeight;

      double displayWidth;
      double displayHeight;
      double leftOffset;
      double topOffset;

      if (videoAspectRatio > containerAspectRatio) {
        // Video is wider than container: Fit Width, black bars on Top/Bottom
        displayWidth = viewableWidth;
        displayHeight = viewableWidth / videoAspectRatio;
        leftOffset = padding.left;
        topOffset = padding.top + (viewableHeight - displayHeight) / 2;
      } else {
        // Video is taller than container: Fit Height, black bars on Left/Right
        displayHeight = viewableHeight;
        displayWidth = viewableHeight * videoAspectRatio;
        topOffset = padding.top;
        leftOffset = padding.left + (viewableWidth - displayWidth) / 2;
      }

      // Check if tap is inside the video area
      if (localX < leftOffset ||
          localX > leftOffset + displayWidth ||
          localY < topOffset ||
          localY > topOffset + displayHeight) {
        print('[FULLSCREEN] Tap in black bars - ignored. Local: ($localX, $localY), Bounds: L$leftOffset, T$topOffset, W$displayWidth, H$displayHeight');
        return;
      }

      // Calculate relative coordinates (0.0 to 1.0)
      relativeX = (localX - leftOffset) / displayWidth;
      relativeY = (localY - topOffset) / displayHeight;
    } else {
      // Fallback
      relativeX = localX / screenSize.width;
      relativeY = localY / screenSize.height;
    }

    // Clamp coordinates to be safe
    relativeX = relativeX.clamp(0.0, 1.0);
    relativeY = relativeY.clamp(0.0, 1.0);
    
    print('[FULLSCREEN] Sent Tap: Rel(${relativeX.toStringAsFixed(3)}, ${relativeY.toStringAsFixed(3)}) at Local(${localX.toInt()}, ${localY.toInt()}) on Screen(${screenSize.width.toInt()}x${screenSize.height.toInt()})');

    // Send control event
    widget.webrtcService.sendControlEvent({
      'type': 'tap',
      'x': relativeX,
      'y': relativeY,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    HapticFeedback.mediumImpact();
  }

  // Track drag state
  Offset? _dragStartLocal;
  Offset? _dragCurrentLocal;

  void _onPanStart(DragStartDetails details, Size screenSize) {
    if (!widget.remoteControlEnabled) return;
    
    // Check if app is in foreground
    if (!_isAppInForeground) {
      print('[FULLSCREEN] App is in background - drag ignored');
      return;
    }
    
    _dragStartLocal = details.localPosition;
    _dragCurrentLocal = details.localPosition;
  }

  void _onPanUpdate(DragUpdateDetails details, Size screenSize) {
    if (!widget.remoteControlEnabled) return;
    _dragCurrentLocal = details.localPosition;
  }

  void _onPanEnd(DragEndDetails details, Size screenSize) {
    if (!widget.remoteControlEnabled ||
        _dragStartLocal == null ||
        _dragCurrentLocal == null)
      return;

    // Send the accumulated drag as a single swipe event
    _sendDragEvent(_dragStartLocal!, _dragCurrentLocal!, screenSize);

    _dragStartLocal = null;
    _dragCurrentLocal = null;
  }

  void _sendDragEvent(Offset startLocal, Offset endLocal, Size screenSize) {
    if (!widget.remoteControlEnabled || !_isAppInForeground) return;

    // 1. Get Video Properties
    double? videoWidth;
    double? videoHeight;

    if (widget.renderer.videoWidth > 0 && widget.renderer.videoHeight > 0) {
      videoWidth = widget.renderer.videoWidth.toDouble();
      videoHeight = widget.renderer.videoHeight.toDouble();
    } else {
      final videoTrack = widget.renderer.srcObject?.getVideoTracks().firstOrNull;
      if (videoTrack != null) {
        final settings = videoTrack.getSettings();
        videoWidth = (settings['width'] as num?)?.toDouble();
        videoHeight = (settings['height'] as num?)?.toDouble();
      }
    }

    double displayWidth = screenSize.width;
    double displayHeight = screenSize.height;
    double leftOffset = 0;
    double topOffset = 0;

    if (videoWidth != null && videoHeight != null && videoWidth > 0 && videoHeight > 0) {
      final padding = MediaQuery.of(context).padding;
      final viewableWidth = screenSize.width - padding.left - padding.right;
      final viewableHeight = screenSize.height - padding.top - padding.bottom;

      final videoAspectRatio = videoWidth / videoHeight;
      final containerAspectRatio = viewableWidth / viewableHeight;

      if (videoAspectRatio > containerAspectRatio) {
        displayWidth = viewableWidth;
        displayHeight = viewableWidth / videoAspectRatio;
        leftOffset = padding.left;
        topOffset = padding.top + (viewableHeight - displayHeight) / 2;
      } else {
        displayHeight = viewableHeight;
        displayWidth = viewableHeight * videoAspectRatio;
        topOffset = padding.top;
        leftOffset = padding.left + (viewableWidth - displayWidth) / 2;
      }
    }

    // 2. Normalize and Clamp
    double relStartX = ((startLocal.dx - leftOffset) / displayWidth).clamp(0.0, 1.0);
    double relStartY = ((startLocal.dy - topOffset) / displayHeight).clamp(0.0, 1.0);
    double relEndX = ((endLocal.dx - leftOffset) / displayWidth).clamp(0.0, 1.0);
    double relEndY = ((endLocal.dy - topOffset) / displayHeight).clamp(0.0, 1.0);

    // 3. Calculate Normalized Delta
    double relDeltaX = relEndX - relStartX;
    double relDeltaY = relEndY - relStartY;

    // 4. Filter tiny accidental drags
    final distance = (startLocal - endLocal).distance;
    if (distance < 10) {
      print('[FULLSCREEN] Drag too small ($distance), ignoring');
      return;
    }

    print('[FULLSCREEN] Sent Drag: Start(${relStartX.toStringAsFixed(3)}, ${relStartY.toStringAsFixed(3)}) -> End(${relEndX.toStringAsFixed(3)}, ${relEndY.toStringAsFixed(3)}) Delta(${relDeltaX.toStringAsFixed(3)}, ${relDeltaY.toStringAsFixed(3)})');

    widget.webrtcService.sendControlEvent({
      'type': 'drag',
      'x': relStartX,
      'y': relStartY,
      'deltaX': relDeltaX,
      'deltaY': relDeltaY,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  // Modified handleTap to use new bounds logic helper or keep as is?
  // We'll keep _handleTap but ensure it's called correctly.

  @override
  Widget build(BuildContext context) {
    // Get accurate screen size from MediaQuery (updates on rotation)
    final mediaQuery = MediaQuery.of(context);
    final screenSize = Size(mediaQuery.size.width, mediaQuery.size.height);
    final isLandscape = screenSize.width > screenSize.height;
    
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: LayoutBuilder(
          builder: (context, constraints) {
            // Use MediaQuery size for accurate dimensions that update on rotation
            final actualScreenSize = Size(mediaQuery.size.width, mediaQuery.size.height);
            final actualIsLandscape = actualScreenSize.width > actualScreenSize.height;

          return Stack(
            children: [
              // Full-screen gesture detector
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // Use onTapDown for immediate response
                  onTapDown: (details) {
                    print('[FULLSCREEN] onTapDown triggered at ${details.localPosition}');
                    _handleTap(details, screenSize);
                  },
                  onPanStart: (details) {
                    print('[FULLSCREEN] onPanStart at ${details.localPosition}');
                    _onPanStart(details, screenSize);
                  },
                  onPanUpdate: (details) {
                    _onPanUpdate(details, screenSize);
                  },
                  onPanEnd: (details) {
                    print('[FULLSCREEN] onPanEnd');
                    _onPanEnd(details, screenSize);
                  },
                  child: Container(color: Colors.transparent),
                ),
              ),

              // Video view (non-interactive, just for display)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: Colors.black,
                    child: SafeArea(
                      child: Center(
                        child: RTCVideoView(
                          widget.renderer,
                          mirror: false,
                          objectFit:
                              RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Top bar background (gradient) - Non-interactive
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(
                    padding: EdgeInsets.only(
                      top: MediaQuery.of(context).padding.top + 10,
                      left: 10,
                      right: 10,
                      bottom: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withOpacity(0.7),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    // Invisible child just to give the container height
                    child: const Row(
                      children: [
                        SizedBox(height: 48), // Approximate height of controls
                      ],
                    ),
                  ),
                ),
              ),

              // Warning banner when app is in background
              if (!_isAppInForeground)
                Positioned(
                  top: MediaQuery.of(context).padding.top + 50,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.orange.withOpacity(0.95),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'App is in background. Bring app to foreground for touch to work.',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Top bar controls - Partially interactive
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: EdgeInsets.only(
                    top: MediaQuery.of(context).padding.top + (isLandscape ? 8 : 10),
                    left: isLandscape ? 16 : 10,
                    right: isLandscape ? 16 : 10,
                    bottom: isLandscape ? 8 : 10,
                  ),
                  child: Row(
                    children: [
                      // Remote control status - Ignore pointer to allow touch through
                      IgnorePointer(
                        child: widget.remoteControlEnabled
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.green.withOpacity(0.9),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.touch_app,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'Touch Active',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.red.withOpacity(0.9),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.block,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'Touch Disabled',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),

                      const Spacer(),

                      // Close button - Interactive
                      Material(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(30),
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(),
                          borderRadius: BorderRadius.circular(30),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            child: const Icon(
                              Icons.close,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
    );
  }
}
