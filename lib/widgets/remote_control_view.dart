import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class RemoteControlView extends StatelessWidget {
  final RTCVideoRenderer renderer;
  final bool enabled;
  final Function(TapDownDetails, Size)? onTap;
  final Function(DragUpdateDetails, Size)? onDrag;
  final Function(ScrollUpdateNotification, Size)? onScroll;

  const RemoteControlView({
    super.key,
    required this.renderer,
    this.enabled = false,
    this.onTap,
    this.onDrag,
    this.onScroll,
  });

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (enabled && onScroll != null) {
          final size = MediaQuery.of(context).size;
          onScroll!(notification, size);
        }
        return false;
      },
      child: GestureDetector(
        onTapDown: enabled && onTap != null
            ? (details) {
                final size = MediaQuery.of(context).size;
                onTap!(details, size);
              }
            : null,
        onPanUpdate: enabled && onDrag != null
            ? (details) {
                final size = MediaQuery.of(context).size;
                onDrag!(DragUpdateDetails(
                  globalPosition: details.globalPosition,
                  localPosition: details.localPosition,
                  delta: details.delta,
                ), size);
              }
            : null,
        child: RTCVideoView(renderer),
      ),
    );
  }
}


