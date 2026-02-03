import 'dart:async';
import 'dart:convert';
// import 'dart:io' if strictly needed, but better to avoid on web
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'firebase_signaling_service.dart';

class WebRTCService {
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  RTCDataChannel? _dataChannel;
  final Function(MediaStream)? onRemoteStream;
  final Function(RTCIceCandidate)? onIceCandidate;
  final Function(Map<String, dynamic>)? onControlEvent;
  final Function(String)? onStatusChange; // New callback
  String? _connectionId;
  StreamSubscription? _signalingSubscription;
  Timer? _pollingTimer;
  Timer? _heartbeatTimer;
  bool _isHost = false;
  final List<RTCIceCandidate> _candidateQueue = []; // Queue for early ICE candidates

  WebRTCService({
    this.onRemoteStream,
    this.onIceCandidate,
    this.onControlEvent,
    this.onConnectionStateChange,
    this.onStatusChange, // Add to constructor
  });

  final Function(RTCPeerConnectionState)? onConnectionStateChange;

  Future<void> setConnectionId(String connectionId, {bool isHost = false}) async {
    _connectionId = connectionId;
    _isHost = isHost;
    print('[WebRTC] Setting connection ID: $connectionId, isHost: $isHost');

    // Initialize connection (won't overwrite if it exists)
    try {
      await FirebaseSignalingService.initializeConnection(connectionId);
      print(
        '[WebRTC] Connection initialized, starting to listen for signaling events',
      );

      // Listen for signaling events
      _signalingSubscription?.cancel();
      _signalingSubscription = FirebaseSignalingService.listen(connectionId)
          .listen(
            (event) {
              print('[WebRTC] Received signaling event: ${event['type']}');
              _handleSignalingEvent(event);
            },
            onError: (error) {
              print('[WebRTC] Error in signaling stream: $error');
            },
          );
    } catch (e) {
      print('[WebRTC] Error initializing connection: $e');
    }
  }

  void _handleSignalingEvent(Map<String, dynamic> event) {
    final type = event['type'] as String;
    final data = event['data'];

    print('[WebRTC] Signaling event received: type=$type, isHost=$_isHost');

    if (type == 'status') {
      print('[WebRTC] Status update: $data');
      if (data is String) {
        onStatusChange?.call(data);
      }
    } else if (type == 'offer' && !_isHost) {
      // Viewer received offer
      print('[WebRTC] Viewer: Received offer from host');
      if (data is Map<String, dynamic>) {
        _handleRemoteOffer(data);
      } else {
        print('[WebRTC] Viewer: Offer data is not a Map: ${data.runtimeType}');
      }
    } else if (type == 'answer' && _isHost) {
      // Host received answer
      print('[WebRTC] Host: Received answer from viewer');
      if (data is Map<String, dynamic>) {
        _handleRemoteAnswer(data);
      } else {
        print('[WebRTC] Host: Answer data is not a Map: ${data.runtimeType}');
      }
    } else if (type == 'ice') {
      // Received ICE candidate - always a Map from Firebase
      print('[WebRTC] Received ICE candidate');
      if (data is Map<String, dynamic>) {
        _handleRemoteIceCandidate(data);
      } else {
        print('[WebRTC] ICE candidate data is not a Map: ${data.runtimeType}');
      }
    } else {
      print('[WebRTC] Unhandled signaling event: type=$type, isHost=$_isHost');
    }
  }

  Future<void> _handleRemoteOffer(Map<String, dynamic> offerData) async {
    if (_peerConnection == null) {
      print('[WebRTC] Viewer: Cannot handle offer - peer connection is null');
      return;
    }

    try {
      print('[WebRTC] Viewer: Processing offer...');
      final offer = RTCSessionDescription(
        offerData['sdp'] as String,
        offerData['type'] as String,
      );
      print('[WebRTC] Viewer: Setting remote description (offer)');
      await _peerConnection!.setRemoteDescription(offer);
      
      // Process queued ICE candidates
      if (_candidateQueue.isNotEmpty) {
        print('[WebRTC] Viewer: Processing ${_candidateQueue.length} queued ICE candidates');
        for (final candidate in _candidateQueue) {
          await _peerConnection!.addCandidate(candidate);
        }
        _candidateQueue.clear();
      }

      // Create and send answer
      print('[WebRTC] Viewer: Creating answer...');
      final answer = await _peerConnection!.createAnswer();
      print('[WebRTC] Viewer: Setting local description (answer)');
      await _peerConnection!.setLocalDescription(answer);

      if (_connectionId != null) {
        print('[WebRTC] Viewer: Storing answer in Firebase');
        await FirebaseSignalingService.storeAnswer(_connectionId!, answer);
        print('[WebRTC] Viewer: Answer stored successfully');
      } else {
        print('[WebRTC] Viewer: Connection ID is null, cannot store answer');
      }
    } catch (e, stackTrace) {
      print('[WebRTC] Viewer: Error handling remote offer: $e');
      print('[WebRTC] Viewer: Stack trace: $stackTrace');
    }
  }

  Future<void> _handleRemoteAnswer(Map<String, dynamic> answerData) async {
    if (_peerConnection == null) {
      print('[WebRTC] Host: Cannot handle answer - peer connection is null');
      return;
    }

    try {
      print('[WebRTC] Host: Processing answer...');
      final answer = RTCSessionDescription(
        answerData['sdp'] as String,
        answerData['type'] as String,
      );
      print('[WebRTC] Host: Setting remote description (answer)');
      await _peerConnection!.setRemoteDescription(answer);
      print('[WebRTC] Host: Answer processed successfully');
      
      // Process queued ICE candidates
      if (_candidateQueue.isNotEmpty) {
        print('[WebRTC] Host: Processing ${_candidateQueue.length} queued ICE candidates');
        for (final candidate in _candidateQueue) {
          await _peerConnection!.addCandidate(candidate);
        }
        _candidateQueue.clear();
      }
    } catch (e, stackTrace) {
      print('[WebRTC] Host: Error handling remote answer: $e');
      print('[WebRTC] Host: Stack trace: $stackTrace');
    }
  }

  Future<void> _handleRemoteIceCandidate(
    Map<String, dynamic> candidateData,
  ) async {
    if (_peerConnection == null) {
      print('[WebRTC] Cannot handle ICE candidate - peer connection is null');
      return;
    }

    // 1. Check Role to prevent self-reflection
    final String? role = candidateData['role'] as String?;
    final String myRole = _isHost ? 'host' : 'viewer';
    
    if (role == myRole) {
      print('[WebRTC] Ignoring own ICE candidate (role: $role)');
      return;
    }

    try {
      final candidate = RTCIceCandidate(
        candidateData['candidate'] as String,
        candidateData['sdpMid'] as String?,
        candidateData['sdpMLineIndex'] as int?,
      );
      
      // 2. Check if Remote Description is set
      // If not, queue the candidate
      if (_peerConnection!.getRemoteDescription() == null) {
         print('[WebRTC] Remote description not set yet, queuing candidate...');
         _candidateQueue.add(candidate);
         return;
      }
      
      await _peerConnection!.addCandidate(candidate);
      print('[WebRTC] ICE candidate added successfully');
    } catch (e, stackTrace) {
      print('[WebRTC] Error handling remote ICE candidate: $e');
      print('[WebRTC] Stack trace: $stackTrace');
    }
  }

  Future<void> initialize() async {
    final configuration = {
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
      ],
      'sdpSemantics': 'unified-plan',
    };

    _peerConnection = await createPeerConnection(configuration);

    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      print(
        '[WebRTC] ICE candidate generated: ${candidate.candidate?.substring(0, candidate.candidate!.length > 50 ? 50 : candidate.candidate!.length)}... (isHost: $_isHost)',
      );
      onIceCandidate?.call(candidate);

      // Automatically send ICE candidate through signaling
      if (_connectionId != null) {
        FirebaseSignalingService.addIceCandidate(
          _connectionId!,
          candidate,
          _isHost ? 'host' : 'viewer',
        ).catchError((e) {
          print('[WebRTC] Error storing ICE candidate: $e');
        });
      } else {
        print('[WebRTC] Connection ID is null, cannot store ICE candidate');
      }
    };

    _peerConnection!.onTrack = (RTCTrackEvent event) {
      print(
        '[WebRTC] onTrack event received: track=${event.track?.kind}, streams=${event.streams.length} (isHost: $_isHost)',
      );
      if (event.streams.isNotEmpty) {
        final stream = event.streams[0];
        print(
          '[WebRTC] Calling onRemoteStream with stream: ${stream.id}, tracks: ${stream.getTracks().length}',
        );
        onRemoteStream?.call(stream);
      } else if (event.track != null) {
        print(
          '[WebRTC] Track exists but no streams in event.streams - this is unusual',
        );
      } else {
        print('[WebRTC] onTrack event has no track and no streams');
      }
    };

    _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
      print('[WebRTC] Connection state changed: $state (isHost: $_isHost)');
      onConnectionStateChange?.call(state);
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        print('[WebRTC] Connection failed!');
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        print('[WebRTC] Connection established!');
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        print('[WebRTC] Connection disconnected!');
      }
    };

    _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
      print('[WebRTC] ICE connection state: $state (isHost: $_isHost)');
    };

    _peerConnection!.onIceGatheringState = (RTCIceGatheringState state) {
      print('[WebRTC] ICE gathering state: $state (isHost: $_isHost)');
    };

    // Set up data channel for remote control (when received from peer)
    _peerConnection!.onDataChannel = (RTCDataChannel channel) {
      print('Data channel received: ${channel.label}, state: ${channel.state}');
      _dataChannel = channel;
      _dataChannel!.onDataChannelState = (RTCDataChannelState state) {
        print('Data channel state changed: $state');
        if (state == RTCDataChannelState.RTCDataChannelOpen) {
          print('Data channel is now open!');
          _startHeartbeat();
        }
      };
      _dataChannel!.onMessage = (RTCDataChannelMessage message) {
        try {
          // Handle heartbeat
          if (message.text == 'ping') {
            // Respond with pong
            _dataChannel?.send(RTCDataChannelMessage('pong'));
            return;
          } else if (message.text == 'pong') {
            // Heartbeat response received
            return;
          }

          final data = jsonDecode(message.text);
          onControlEvent?.call(data as Map<String, dynamic>);
        } catch (e) {
          print('Error parsing control event: $e');
        }
      };
    };
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    // Send a heartbeat every 5 seconds to keep the connection alive
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (_dataChannel != null &&
          _dataChannel!.state == RTCDataChannelState.RTCDataChannelOpen) {
        try {
          _dataChannel!.send(RTCDataChannelMessage('ping'));
        } catch (e) {
          print('[WebRTC] Heartbeat failed: $e');
        }
      }
    });
    print('[WebRTC] Heartbeat started');
  }

  Future<void> createDataChannel(String label) async {
    if (_peerConnection == null) return;

    final dataChannelDict = RTCDataChannelInit();
    _dataChannel = await _peerConnection!.createDataChannel(
      label,
      dataChannelDict,
    );

    // Wait for data channel to open
    _dataChannel!.onDataChannelState = (RTCDataChannelState state) {
      print('Data channel state: $state');
      if (state == RTCDataChannelState.RTCDataChannelOpen) {
        _startHeartbeat();
      }
    };

    _dataChannel!.onMessage = (RTCDataChannelMessage message) {
      try {
        // Handle heartbeat
        if (message.text == 'ping') {
          _dataChannel?.send(RTCDataChannelMessage('pong'));
          return;
        } else if (message.text == 'pong') {
          return;
        }

        final data = jsonDecode(message.text);
        onControlEvent?.call(data as Map<String, dynamic>);
      } catch (e) {
        print('Error parsing control event: $e');
      }
    };

    // Wait a bit for the channel to initialize
    await Future.delayed(const Duration(milliseconds: 500));
  }

  Future<void> sendControlEvent(Map<String, dynamic> event) async {
    if (_dataChannel == null) {
      return;
    }

    // Check if channel is open, if not wait a bit
    if (_dataChannel!.state != RTCDataChannelState.RTCDataChannelOpen) {
      // Wait for channel to open (max 2 seconds)
      int attempts = 0;
      while (_dataChannel!.state != RTCDataChannelState.RTCDataChannelOpen &&
          attempts < 20) {
        await Future.delayed(const Duration(milliseconds: 100));
        attempts++;
      }

      if (_dataChannel!.state != RTCDataChannelState.RTCDataChannelOpen) {
        return; // Channel not ready, silently fail
      }
    }

    try {
      final message = jsonEncode(event);
      _dataChannel!.send(RTCDataChannelMessage(message));
    } catch (e) {
      // Silently fail - channel might be closing
    }
  }

  Future<MediaStream> startScreenCapture() async {
    try {
      MediaStream stream;

      if (kIsWeb) {
        // Web platform - use getDisplayMedia
        stream = await navigator.mediaDevices.getDisplayMedia({
          'video': {
            'mandatory': {'source': 'screen'},
          },
          'audio': false,
        });
      } else if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        // Mobile platform - flutter_webrtc supports getDisplayMedia on native
        // This will trigger the native screen capture UI
        // On Android: Uses MediaProjection API
        // On iOS: Uses ReplayKit

        // CRITICAL: For Android 16+ (and 14+ best practice), the foreground service MUST be running
        // when MediaProjection.start() is called (which happens in startCapture).
        // We start the service BEFORE getDisplayMedia so it's ready when needed.
        if (defaultTargetPlatform == TargetPlatform.android) {
          try {
            const platform = MethodChannel(
              'com.example.remote_control/screen_capture',
            );
            // Android 14+ specific: The service start is now handled via
            // MainActivity's onActivityResult interception to avoid double dialogs.
            // We don't need to explicitly start it here anymore.
            // But we keep the channel for 'stopForegroundService' later.
            print(
              '[WebRTC] Skipping explicit service start (handled via interception)',
            );

            /* Previous logic for reference:
            await platform.invokeMethod('requestScreenPermission');
            await Future.delayed(const Duration(milliseconds: 500));
            */
          } catch (e) {
            print('[WebRTC] Warning during setup: $e');
            // Continue - let interception handle it
          }
        }

        try {
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
            // NEW: Explicitly ensure service is bound and ready before we ask for permission
            // This is critical for Android 14+ to prevent SecurityException
            try {
              const platform = MethodChannel(
                'com.example.remote_control/screen_capture',
              );
              print('[WebRTC] Ensuring foreground service is ready...');
              await platform.invokeMethod('ensureServiceStarted');
              print('[WebRTC] Foreground service verified ready');
            } catch (e) {
              print('[WebRTC] Warning: Failed to ensure service started: $e');
              // We continue, as it might work anyway or we want the real error to show
            }
          }

          // Request screen capture permission (this triggers MediaProjection dialog)
          // The service is already running, which is required for Android 16+
          stream = await navigator.mediaDevices.getDisplayMedia({
            'video': {
              'source': 'screen',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
              'frameRate': {'ideal': 30},
            },
            'audio': false,
          });

          // Check if stream is valid and has video tracks
          if (stream == null) {
            throw Exception('Screen capture was cancelled');
          }

          // Minimal wait for tracks to be added
          await Future.delayed(const Duration(milliseconds: 100));

          if (stream.getVideoTracks().isEmpty) {
            await stream.dispose();
            throw Exception(
              'Screen capture was cancelled or no video track available',
            );
          }
        } catch (e) {
          // If getDisplayMedia fails, stop the service we started
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
            try {
              const platform = MethodChannel(
                'com.example.remote_control/screen_capture',
              );
              await platform.invokeMethod('stopForegroundService');
            } catch (_) {
              // Ignore errors stopping service
            }
          }

          // If getDisplayMedia fails, provide helpful error
          final errorMessage = e.toString();
          if (errorMessage.contains('cancelled') ||
              errorMessage.contains('cancel')) {
            throw Exception('Screen capture was cancelled. Please try again.');
          }
          throw Exception(
            'Screen capture failed. Please ensure:\n'
            '1. Screen recording permission is granted\n'
            '2. Select "Entire screen" or a specific window\n'
            '3. The app has proper permissions in device settings\n'
            'Error: $e',
          );
        }
      } else {
        // Desktop platforms (Windows, macOS, Linux)
        stream = await navigator.mediaDevices.getDisplayMedia({
          'video': {
            'mandatory': {'source': 'screen'},
          },
          'audio': false,
        });
      }

      _localStream = stream;

      // Add tracks to peer connection
      // For Unified Plan, we can use addTrack or addTransceiver
      for (var track in _localStream!.getTracks()) {
        print('[WebRTC] Adding track: ${track.kind} (${track.id}) to peer connection');
        await _peerConnection!.addTrack(track, _localStream!);
      }

      return _localStream!;
    } catch (e) {
      print('Error starting screen capture: $e');
      rethrow;
    }
  }

  Future<void> createOffer() async {
    if (_peerConnection == null) {
      print('[WebRTC] Host: Cannot create offer - peer connection is null');
      return;
    }

    try {
      print('[WebRTC] Host: Creating offer...');
      final offer = await _peerConnection!.createOffer();
      print('[WebRTC] Host: Offer created, setting local description...');
      await _peerConnection!.setLocalDescription(offer);
      print('[WebRTC] Host: Local description set');

      // Automatically send offer through signaling
      if (_connectionId != null) {
        print('[WebRTC] Host: Storing offer in Firebase...');
        await FirebaseSignalingService.storeOffer(_connectionId!, offer);
        print('[WebRTC] Host: Offer stored successfully');
      } else {
        print('[WebRTC] Host: Connection ID is null, cannot store offer');
      }
    } catch (e, stackTrace) {
      print('[WebRTC] Host: Error creating offer: $e');
      print('[WebRTC] Host: Stack trace: $stackTrace');
      rethrow;
    }
  }

  Future<void> createAnswer() async {
    if (_peerConnection == null) return;

    final answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
  }

  Future<void> setRemoteDescription(RTCSessionDescription description) async {
    if (_peerConnection == null) return;
    await _peerConnection!.setRemoteDescription(description);
  }

  Future<void> addIceCandidate(RTCIceCandidate candidate) async {
    if (_peerConnection == null) return;
    await _peerConnection!.addCandidate(candidate);
  }

  Future<RTCSessionDescription?> getLocalDescription() async {
    if (_peerConnection == null) return null;
    return await _peerConnection!.getLocalDescription();
  }

  Future<void> ensureServiceRunning() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        const platform = MethodChannel(
          'com.example.remote_control/screen_capture',
        );
        await platform.invokeMethod('ensureServiceStarted');
      } catch (e) {
        print('[WebRTC] Error ensuring service running: $e');
      }
    }
  }

  Future<void> dispose() async {
    _signalingSubscription?.cancel();
    _pollingTimer?.cancel();
    _heartbeatTimer?.cancel();

    if (_connectionId != null) {
      await FirebaseSignalingService.cleanup(_connectionId!);
    }

    await _dataChannel?.close();
    await _localStream?.dispose();
    await _peerConnection?.close();

    // Stop foreground service on Android
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        // Allow MediaProjection to fully tear down (release tokens) before killing the service
        // This prevents race conditions where the OS sees a running projection without a service
        await Future.delayed(const Duration(milliseconds: 200));

        const platform = MethodChannel(
          'com.example.remote_control/screen_capture',
        );
        await platform.invokeMethod('stopForegroundService');
        print('[WebRTC] Foreground service stopped');
      } catch (e) {
        print('[WebRTC] Warning: Could not stop foreground service: $e');
      }
    }

    _dataChannel = null;
    _localStream = null;
    _peerConnection = null;
    _connectionId = null;
    _signalingSubscription = null;
    _pollingTimer = null;
  }

  Future<void> resetForNewConnection({
    bool remoteControlEnabled = false,
  }) async {
    print('[WebRTC] Resetting for new connection...');

    // 1. Close existing peer connection and data channel
    await _dataChannel?.close();
    await _peerConnection?.close();
    _peerConnection = null;
    _peerConnection = null;
    _dataChannel = null;
    _heartbeatTimer?.cancel();
    _candidateQueue.clear();

    // 2. Cancel old signaling subscription temporarily
    // _signalingSubscription?.cancel(); // We actually keep listening, or re-setup logic?
    // The existing subscription might receive events for the OLD connection if we don't reset firebase first.

    // 3. Create new peer connection
    await initialize();

    // 4. Add existing local stream tracks to new PC
    if (_localStream != null) {
      print('[WebRTC] Re-adding local stream tracks to new peer connection');
      for (var track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
    }

    // 5. Reset Firebase state and Create new Offer
    if (_connectionId != null) {
      print('[WebRTC] Resetting Firebase connection data');
      await FirebaseSignalingService.resetConnection(
        _connectionId!,
        remoteControlEnabled: remoteControlEnabled,
      );

      // Re-create data channel for remote control
      // This was missing! Viewer expects Host to create it.
      await createDataChannel('control');

      // We don't need to re-subscribe to signaling if the stream controller in FirebaseSignalingService
      // is still alive and we didn't cancel _signalingSubscription.
      // However, to be safe and ensure clean state:
      await createOffer();
    }
  }
}
