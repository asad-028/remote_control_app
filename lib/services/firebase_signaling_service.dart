import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class _SubscriptionManager {
  final StreamSubscription offerSubscription;
  final StreamSubscription answerSubscription;
  final StreamSubscription iceSubscription;
  final StreamSubscription remoteControlSubscription;
  final StreamSubscription statusSubscription;
  
  _SubscriptionManager({
    required this.offerSubscription,
    required this.answerSubscription,
    required this.iceSubscription,
    required this.remoteControlSubscription,
    required this.statusSubscription,
  });
  
  void cancel() {
    offerSubscription.cancel();
    answerSubscription.cancel();
    iceSubscription.cancel();
    remoteControlSubscription.cancel();
    statusSubscription.cancel();
  }
}

enum ConnectionStatus {
  unknown,
  waiting,
  connecting,
  connected,
  disconnected,
  ended,
}

enum ConnectionIdStatus {
  valid,
  invalid,
  busy,
}

/// Firebase Realtime Database signaling service
/// Handles WebRTC signaling through Firebase
class FirebaseSignalingService {
  static final DatabaseReference _database = FirebaseDatabase.instance.ref();
  static final Map<String, _SubscriptionManager> _subscriptions = {};
  
  /// Initialize signaling for a connection ID
  /// Only initializes if the connection doesn't exist
  static Future<void> initializeConnection(String connectionId) async {
    final connectionRef = _database.child('connections/$connectionId');
    
    // Check if connection already exists
    final snapshot = await connectionRef.get();
    if (snapshot.exists && snapshot.value != null) {
      print('[Firebase] Connection $connectionId already exists, not overwriting');
      return;
    }
    
    // Only initialize if it doesn't exist
    await connectionRef.set({
      'offer': null,
      'answer': null,
      'iceCandidates': {},
      'remoteControlEnabled': false,
      'status': 'waiting',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    print('[Firebase] Initialized new connection: $connectionId');
    
    // Set up onDisconnect to update status if app is killed/crashes
    await connectionRef.onDisconnect().update({
      'status': 'disconnected',
      'updatedAt': ServerValue.timestamp,
    });
  }

  /// Reset connection for a new session (clears old signaling data)
  /// [remoteControlEnabled] optionally sets the initial remote control state
  static Future<void> resetConnection(String connectionId, {bool remoteControlEnabled = false}) async {
    final connectionRef = _database.child('connections/$connectionId');
    await connectionRef.update({
      'offer': null,
      'answer': null,
      'iceCandidates': null,
      'remoteControlEnabled': remoteControlEnabled,
      'status': 'waiting',
      'updatedAt': ServerValue.timestamp,
    });
    print('[Firebase] Reset connection data for: $connectionId (Remote Control: $remoteControlEnabled)');
  }

  /// Check if a connection ID is valid and available
  static Future<ConnectionIdStatus> checkConnectionId(String connectionId) async {
    final snapshot = await _database.child('connections/$connectionId').get();
    
    if (!snapshot.exists || snapshot.value == null) {
      return ConnectionIdStatus.invalid;
    }
    
    final data = snapshot.value as Map;
    final status = data['status'] as String?;
    final answer = data['answer'];
    
    // If status is 'connected' or 'connecting', or if 'answer' exists (legacy check), it is busy
    // We allow 'waiting' status
    if (status == 'waiting' || (status == null && answer == null)) {
      return ConnectionIdStatus.valid;
    } else {
      return ConnectionIdStatus.busy;
    }
  }

  /// Update connection status
  static Future<void> updateStatus(String connectionId, String status) async {
    await _database.child('connections/$connectionId').update({
      'status': status,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
  
  /// Store offer
  static Future<void> storeOffer(String connectionId, RTCSessionDescription offer) async {
    final connectionRef = _database.child('connections/$connectionId');
    await connectionRef.update({
      'offer': {
        'sdp': offer.sdp,
        'type': offer.type,
      },
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
  
  /// Store answer
  static Future<void> storeAnswer(String connectionId, RTCSessionDescription answer) async {
    final connectionRef = _database.child('connections/$connectionId');
    await connectionRef.update({
      'answer': {
        'sdp': answer.sdp,
        'type': answer.type,
      },
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
  
  /// Add ICE candidate with role ('host' or 'viewer')
  static Future<void> addIceCandidate(String connectionId, RTCIceCandidate candidate, String role) async {
    final candidatesRef = _database.child('connections/$connectionId/iceCandidates');
    final candidateKey = candidatesRef.push().key;
    await candidatesRef.child(candidateKey!).set({
      'candidate': candidate.candidate,
      'sdpMid': candidate.sdpMid,
      'sdpMLineIndex': candidate.sdpMLineIndex,
      'role': role,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }
  
  /// Set remote control enabled
  static Future<void> setRemoteControlEnabled(String connectionId, bool enabled) async {
    final connectionRef = _database.child('connections/$connectionId');
    await connectionRef.update({
      'remoteControlEnabled': enabled,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
  
  /// Get remote control enabled
  static Future<bool> getRemoteControlEnabled(String connectionId) async {
    final snapshot = await _database.child('connections/$connectionId/remoteControlEnabled').get();
    return snapshot.value as bool? ?? false;
  }
  
  /// Listen for signaling events
  static Stream<Map<String, dynamic>> listen(String connectionId) {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    final connectionRef = _database.child('connections/$connectionId');
    
    // Cancel existing subscription if any
    _subscriptions[connectionId]?.cancel();
    
    StreamSubscription? offerSubscription;
    StreamSubscription? answerSubscription;
    StreamSubscription? iceSubscription;
    StreamSubscription? remoteControlSubscription;
    StreamSubscription? statusSubscription;
    
    // Listen for offer changes AND check initial value
    offerSubscription = connectionRef.child('offer').onValue.listen((event) {
      final data = event.snapshot.value;
      print('[Firebase] Offer event received: ${data != null ? 'has data' : 'null'}');
      if (data != null && data is Map) {
        print('[Firebase] Sending offer to listener');
        controller.add({
          'type': 'offer',
          'data': {
            'sdp': data['sdp'] as String,
            'type': data['type'] as String,
          },
        });
      } else {
        print('[Firebase] Offer data is null or not a Map');
      }
    });
    
    // Also check if offer already exists when listener starts
    connectionRef.child('offer').once().then((event) {
      final data = event.snapshot.value;
      if (data != null && data is Map) {
        print('[Firebase] Found existing offer, sending to listener');
        controller.add({
          'type': 'offer',
          'data': {
            'sdp': data['sdp'] as String,
            'type': data['type'] as String,
          },
        });
      }
    }).catchError((e) {
      print('[Firebase] Error checking existing offer: $e');
    });
    
    // Listen for answer changes AND check initial value
    answerSubscription = connectionRef.child('answer').onValue.listen((event) {
      final data = event.snapshot.value;
      print('[Firebase] Answer event received: ${data != null ? 'has data' : 'null'}');
      if (data != null && data is Map) {
        print('[Firebase] Sending answer to listener');
        controller.add({
          'type': 'answer',
          'data': {
            'sdp': data['sdp'] as String,
            'type': data['type'] as String,
          },
        });
      }
    });
    
    // Also check if answer already exists when listener starts
    connectionRef.child('answer').once().then((event) {
      final data = event.snapshot.value;
      if (data != null && data is Map) {
        print('[Firebase] Found existing answer, sending to listener');
        controller.add({
          'type': 'answer',
          'data': {
            'sdp': data['sdp'] as String,
            'type': data['type'] as String,
          },
        });
      }
    }).catchError((e) {
      print('[Firebase] Error checking existing answer: $e');
    });
    
    // Listen for ICE candidates
    iceSubscription = connectionRef.child('iceCandidates').onChildAdded.listen((event) {
      final data = event.snapshot.value;
      print('[Firebase] ICE candidate event received');
      if (data != null && data is Map) {
        controller.add({
          'type': 'ice',
          'data': {
            'candidate': data['candidate'] as String,
            'sdpMid': data['sdpMid'] as String?,
            'sdpMLineIndex': data['sdpMLineIndex'] as int?,
            'role': data['role'] as String?, // Pass role
          },
        });
      }
    });
    
    // Also get existing ICE candidates when listener starts
    connectionRef.child('iceCandidates').once().then((event) {
      final data = event.snapshot.value;
      if (data != null && data is Map) {
        print('[Firebase] Found existing ICE candidates, sending to listener');
        data.forEach((key, value) {
          if (value is Map) {
            controller.add({
              'type': 'ice',
              'data': {
                'candidate': value['candidate'] as String,
                'sdpMid': value['sdpMid'] as String?,
                'sdpMLineIndex': value['sdpMLineIndex'] as int?,
                'role': value['role'] as String?, // Pass role
              },
            });
          }
        });
      }
    }).catchError((e) {
      print('[Firebase] Error checking existing ICE candidates: $e');
    });
    
    // Listen for remote control changes
    remoteControlSubscription = connectionRef.child('remoteControlEnabled').onValue.listen((event) {
      final enabled = event.snapshot.value as bool? ?? false;
      controller.add({
        'type': 'remoteControl',
        'data': enabled,
      });
    });

    // Listen for status changes
    statusSubscription = connectionRef.child('status').onValue.listen((event) {
      final status = event.snapshot.value as String?;
      if (status != null) {
        controller.add({
          'type': 'status',
          'data': status,
        });
      }
    });
    
    // Store subscriptions for cleanup
    _subscriptions[connectionId] = _SubscriptionManager(
      offerSubscription: offerSubscription,
      answerSubscription: answerSubscription,
      iceSubscription: iceSubscription,
      remoteControlSubscription: remoteControlSubscription,
      statusSubscription: statusSubscription,
    );
    
    // When controller is closed, cancel all subscriptions
    controller.onCancel = () {
      _subscriptions[connectionId]?.cancel();
      _subscriptions.remove(connectionId);
    };
    
    return controller.stream;
  }
  
  /// Clean up connection data
  static Future<void> cleanup(String connectionId) async {
    _subscriptions[connectionId]?.cancel();
    _subscriptions.remove(connectionId);
    
    // Optionally delete the connection data after a delay
    // This allows the other peer to finish disconnecting
    // await Future.delayed(const Duration(seconds: 5));
    // await _database.child('connections/$connectionId').remove();
  }
}

