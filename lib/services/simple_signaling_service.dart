import 'dart:async';
import 'dart:convert';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

/// Simple HTTP-based signaling service
/// Uses a simple REST API to exchange WebRTC signaling data
/// You can host this on any server or use a free service like Firebase Functions
class SimpleSignalingService {
  // For local testing, you can use a simple HTTP server
  // For production, replace with your signaling server URL
  static const String _baseUrl = 'https://your-signaling-server.com/api';
  
  // Alternative: Use a free service like Firebase Functions or a simple Node.js server
  // For now, we'll use a polling-based approach with a simple server
  
  /// Send offer to signaling server
  static Future<void> sendOffer(String connectionId, RTCSessionDescription offer) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/offer/$connectionId'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'sdp': offer.sdp,
          'type': offer.type,
        }),
      );
      
      if (response.statusCode != 200) {
        throw Exception('Failed to send offer: ${response.statusCode}');
      }
    } catch (e) {
      // If server is not available, we'll use local storage approach
      print('Signaling server not available, using local approach: $e');
    }
  }

  /// Get offer from signaling server
  static Future<RTCSessionDescription?> getOffer(String connectionId) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/offer/$connectionId'),
      );
      
      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final data = jsonDecode(response.body);
        return RTCSessionDescription(data['sdp'] as String, data['type'] as String);
      }
    } catch (e) {
      print('Error getting offer: $e');
    }
    return null;
  }

  /// Send answer to signaling server
  static Future<void> sendAnswer(String connectionId, RTCSessionDescription answer) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/answer/$connectionId'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'sdp': answer.sdp,
          'type': answer.type,
        }),
      );
      
      if (response.statusCode != 200) {
        throw Exception('Failed to send answer: ${response.statusCode}');
      }
    } catch (e) {
      print('Error sending answer: $e');
    }
  }

  /// Get answer from signaling server
  static Future<RTCSessionDescription?> getAnswer(String connectionId) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/answer/$connectionId'),
      );
      
      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final data = jsonDecode(response.body);
        return RTCSessionDescription(data['sdp'] as String, data['type'] as String);
      }
    } catch (e) {
      print('Error getting answer: $e');
    }
    return null;
  }

  /// Send ICE candidate
  static Future<void> sendIceCandidate(String connectionId, RTCIceCandidate candidate) async {
    try {
      await http.post(
        Uri.parse('$_baseUrl/ice/$connectionId'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        }),
      );
    } catch (e) {
      print('Error sending ICE candidate: $e');
    }
  }

  /// Get ICE candidates
  static Future<List<RTCIceCandidate>> getIceCandidates(String connectionId) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/ice/$connectionId'),
      );
      
      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final List<dynamic> data = jsonDecode(response.body);
        return data.map((c) => RTCIceCandidate(
          c['candidate'] as String,
          c['sdpMid'] as String?,
          c['sdpMLineIndex'] as int?,
        )).toList();
      }
    } catch (e) {
      print('Error getting ICE candidates: $e');
    }
    return [];
  }
}


