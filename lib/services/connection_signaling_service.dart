import 'dart:async';
import 'dart:convert';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// In-memory signaling service using SharedPreferences as a simple store
/// This works for testing but for production, use a proper signaling server
/// 
/// For production, you should:
/// 1. Set up a WebSocket server (Node.js, Python, etc.)
/// 2. Or use Firebase Realtime Database
/// 3. Or use a service like Socket.io
class ConnectionSignalingService {
  static final Map<String, Map<String, dynamic>> _signalingData = {};
  static final Map<String, StreamController<Map<String, dynamic>>> _listeners = {};
  
  /// Initialize signaling for a connection ID
  static Future<void> initializeConnection(String connectionId) async {
    _signalingData[connectionId] = {
      'offer': null,
      'answer': null,
      'iceCandidates': [],
      'remoteControlEnabled': false,
    };
  }
  
  /// Store offer
  static Future<void> storeOffer(String connectionId, RTCSessionDescription offer) async {
    if (!_signalingData.containsKey(connectionId)) {
      await initializeConnection(connectionId);
    }
    
    _signalingData[connectionId]!['offer'] = {
      'sdp': offer.sdp,
      'type': offer.type,
    };
    
    _notifyListeners(connectionId, 'offer', _signalingData[connectionId]!['offer']);
  }
  
  /// Get offer
  static RTCSessionDescription? getOffer(String connectionId) {
    final offerData = _signalingData[connectionId]?['offer'];
    if (offerData != null) {
      return RTCSessionDescription(offerData['sdp'] as String, offerData['type'] as String);
    }
    return null;
  }
  
  /// Store answer
  static Future<void> storeAnswer(String connectionId, RTCSessionDescription answer) async {
    if (!_signalingData.containsKey(connectionId)) {
      await initializeConnection(connectionId);
    }
    
    _signalingData[connectionId]!['answer'] = {
      'sdp': answer.sdp,
      'type': answer.type,
    };
    
    _notifyListeners(connectionId, 'answer', _signalingData[connectionId]!['answer']);
  }
  
  /// Get answer
  static RTCSessionDescription? getAnswer(String connectionId) {
    final answerData = _signalingData[connectionId]?['answer'];
    if (answerData != null) {
      return RTCSessionDescription(answerData['sdp'] as String, answerData['type'] as String);
    }
    return null;
  }
  
  /// Add ICE candidate
  static Future<void> addIceCandidate(String connectionId, RTCIceCandidate candidate) async {
    if (!_signalingData.containsKey(connectionId)) {
      await initializeConnection(connectionId);
    }
    
    final candidates = _signalingData[connectionId]!['iceCandidates'] as List;
    final candidateData = {
      'candidate': candidate.candidate,
      'sdpMid': candidate.sdpMid,
      'sdpMLineIndex': candidate.sdpMLineIndex,
    };
    candidates.add(candidateData);
    
    // Send as map, not the object itself
    _notifyListeners(connectionId, 'ice', candidateData);
  }
  
  /// Get ICE candidates
  static List<RTCIceCandidate> getIceCandidates(String connectionId) {
    final candidates = _signalingData[connectionId]?['iceCandidates'] as List?;
    if (candidates != null) {
      return candidates.map((c) => RTCIceCandidate(
        c['candidate'] as String,
        c['sdpMid'] as String?,
        c['sdpMLineIndex'] as int?,
      )).toList();
    }
    return [];
  }
  
  /// Listen for signaling events
  static Stream<Map<String, dynamic>> listen(String connectionId) {
    if (!_listeners.containsKey(connectionId)) {
      _listeners[connectionId] = StreamController<Map<String, dynamic>>.broadcast();
    }
    return _listeners[connectionId]!.stream;
  }
  
  static void _notifyListeners(String connectionId, String type, dynamic data) {
    if (_listeners.containsKey(connectionId)) {
      _listeners[connectionId]!.add({
        'type': type,
        'data': data,
      });
    }
  }
  
  /// Clean up connection data
  static Future<void> cleanup(String connectionId) async {
    _signalingData.remove(connectionId);
    _listeners[connectionId]?.close();
    _listeners.remove(connectionId);
  }
  
  /// Set remote control enabled
  static void setRemoteControlEnabled(String connectionId, bool enabled) {
    if (!_signalingData.containsKey(connectionId)) {
      initializeConnection(connectionId);
    }
    _signalingData[connectionId]!['remoteControlEnabled'] = enabled;
  }
  
  /// Get remote control enabled
  static bool getRemoteControlEnabled(String connectionId) {
    return _signalingData[connectionId]?['remoteControlEnabled'] ?? false;
  }
}

