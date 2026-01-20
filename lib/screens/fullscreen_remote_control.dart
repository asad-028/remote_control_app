import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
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

class _FullscreenRemoteControlState extends State<FullscreenRemoteControl> {
  @override
  void initState() {
    super.initState();
    // Set fullscreen mode
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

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

  @override
  void dispose() {
    // Restore system UI
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  void _handleTap(TapDownDetails details, Size screenSize) {
    if (!widget.remoteControlEnabled) {
      print('[FULLSCREEN] Remote control is disabled - ignoring tap');
      return;
    }

    // Get video dimensions
    // Get video dimensions
    double? videoWidth;
    double? videoHeight;

    if (widget.renderer.videoWidth > 0 && widget.renderer.videoHeight > 0) {
      videoWidth = widget.renderer.videoWidth.toDouble();
      videoHeight = widget.renderer.videoHeight.toDouble();
    } else {
      final videoTrack = widget.renderer.srcObject
          ?.getVideoTracks()
          .firstOrNull;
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
      final videoAspectRatio = videoWidth / videoHeight;
      final containerAspectRatio = screenSize.width / screenSize.height;

      double displayWidth;
      double displayHeight;
      double leftOffset;
      double topOffset;

      if (videoAspectRatio > containerAspectRatio) {
        // Video is wider than container: Fit Width, black bars on Top/Bottom
        displayWidth = screenSize.width;
        displayHeight = screenSize.width / videoAspectRatio;
        leftOffset = 0;
        topOffset = (screenSize.height - displayHeight) / 2;
      } else {
        // Video is taller than container: Fit Height, black bars on Left/Right
        displayHeight = screenSize.height;
        displayWidth = screenSize.height * videoAspectRatio;
        topOffset = 0;
        leftOffset = (screenSize.width - displayWidth) / 2;
      }

      final localX = details.localPosition.dx;
      final localY = details.localPosition.dy;

      // Check if tap is inside the video area
      if (localX < leftOffset ||
          localX > leftOffset + displayWidth ||
          localY < topOffset ||
          localY > topOffset + displayHeight) {
        print('[FULLSCREEN] Tap detected in black bars - ignoring');
        return;
      }

      // Calculate relative coordinates based on the display video area
      relativeX = (localX - leftOffset) / displayWidth;
      relativeY = (localY - topOffset) / displayHeight;

      print('[FULLSCREEN] Tap relative to video: ($relativeX, $relativeY)');
    } else {
      // Fallback if settings are missing
      relativeX = details.localPosition.dx / screenSize.width;
      relativeY = details.localPosition.dy / screenSize.height;
      print(
        '[FULLSCREEN] Video dimensions missing, using full screen relative: ($relativeX, $relativeY)',
      );
    }

    // Clamp coordinates to be safe 0.0-1.0
    relativeX = relativeX.clamp(0.0, 1.0);
    relativeY = relativeY.clamp(0.0, 1.0);

    // Send control event
    widget.webrtcService.sendControlEvent({
      'type': 'tap',
      'x': relativeX,
      'y': relativeY,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    // Haptic feedback
    HapticFeedback.mediumImpact();

    // Show visual feedback
    // ScaffoldMessenger.of(context).clearSnackBars(); // Clear previous to prevent stacking delay
    // ScaffoldMessenger.of(context).showSnackBar(
    //   SnackBar(
    //     content: Text('Tap sent: (${(relativeX * 100).toStringAsFixed(0)}%, ${(relativeY * 100).toStringAsFixed(0)}%)'),
    //     duration: const Duration(milliseconds: 300),
    //     behavior: SnackBarBehavior.floating,
    //   ),
    // );
  }

  // Track drag state
  Offset? _dragStartLocal;
  Offset? _dragCurrentLocal;

  void _onPanStart(DragStartDetails details, Size screenSize) {
    if (!widget.remoteControlEnabled) return;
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
    // 1. Get Video Properties (Precise Bounds Calculation)
    // 1. Get Video Properties (Precise Bounds Calculation)
    double? videoWidth;
    double? videoHeight;

    if (widget.renderer.videoWidth > 0 && widget.renderer.videoHeight > 0) {
      videoWidth = widget.renderer.videoWidth.toDouble();
      videoHeight = widget.renderer.videoHeight.toDouble();
    } else {
      final videoTrack = widget.renderer.srcObject
          ?.getVideoTracks()
          .firstOrNull;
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

    if (videoWidth != null &&
        videoHeight != null &&
        videoWidth > 0 &&
        videoHeight > 0) {
      final videoAspectRatio = videoWidth / videoHeight;
      final containerAspectRatio = screenSize.width / screenSize.height;

      if (videoAspectRatio > containerAspectRatio) {
        displayWidth = screenSize.width;
        displayHeight = screenSize.width / videoAspectRatio;
        leftOffset = 0;
        topOffset = (screenSize.height - displayHeight) / 2;
      } else {
        displayHeight = screenSize.height;
        displayWidth = screenSize.height * videoAspectRatio;
        topOffset = 0;
        leftOffset = (screenSize.width - displayWidth) / 2;
      }
    }

    // 2. Normalize Start
    double relStartX = (startLocal.dx - leftOffset) / displayWidth;
    double relStartY = (startLocal.dy - topOffset) / displayHeight;

    // 3. Normalize End
    double relEndX = (endLocal.dx - leftOffset) / displayWidth;
    double relEndY = (endLocal.dy - topOffset) / displayHeight;

    // 4. Calculate Delta
    double relDeltaX = relEndX - relStartX;
    double relDeltaY = relEndY - relStartY;

    // 5. Filter tiny accidental drags (taps)
    final distance = (startLocal - endLocal).distance;
    if (distance < 10) {
      print('[FULLSCREEN] Drag too small (tap?), ignoring');
      return;
    }

    print(
      '[FULLSCREEN] Sending Swipe (Drag): Start($relStartX, $relStartY) Delta($relDeltaX, $relDeltaY)',
    );

    // Clamp coordinates to valid video area (0.0 - 1.0)
    // We allow start/end to be slightly outside if user dragged from specific points,
    // but the host expects 0-1.

    widget.webrtcService.sendControlEvent({
      'type': 'drag',
      'x': relStartX.clamp(0.0, 1.0),
      'y': relStartY.clamp(0.0, 1.0),
      'deltaX': relDeltaX,
      'deltaY': relDeltaY,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    // HapticFeedback.lightImpact();

    // ScaffoldMessenger.of(context).clearSnackBars();
    // ScaffoldMessenger.of(context).showSnackBar(
    //   const SnackBar(
    //     content: Text('Swipe sent'),
    //     duration: Duration(milliseconds: 300),
    //     behavior: SnackBarBehavior.floating,
    //   ),
    //);
  }

  // Modified handleTap to use new bounds logic helper or keep as is?
  // We'll keep _handleTap but ensure it's called correctly.

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final screenSize = Size(constraints.maxWidth, constraints.maxHeight);

          return Stack(
            children: [
              // Full-screen gesture detector
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  // Use onTapUp instead of onTapDown to better distinguish from Pan
                  onTapUp: (details) {
                    print('[FULLSCREEN] onTapUp triggered');
                    _handleTap(
                      TapDownDetails(localPosition: details.localPosition),
                      screenSize,
                    );
                  },
                  onPanStart: (details) => _onPanStart(details, screenSize),
                  onPanUpdate: (details) => _onPanUpdate(details, screenSize),
                  onPanEnd: (details) => _onPanEnd(details, screenSize),
                  child: Container(color: Colors.transparent),
                ),
              ),

              // Video view (non-interactive, just for display)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: Colors.black,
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

              // Top bar controls - Partially interactive
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: EdgeInsets.only(
                    top: MediaQuery.of(context).padding.top + 10,
                    left: 10,
                    right: 10,
                    bottom: 10,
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
    );
  }
}
