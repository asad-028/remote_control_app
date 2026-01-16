import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class ConnectionIdDisplay extends StatelessWidget {
  final String connectionId;
  final RTCSessionDescription? offer;
  final List<RTCIceCandidate> iceCandidates;

  const ConnectionIdDisplay({
    super.key,
    required this.connectionId,
    this.offer,
    required this.iceCandidates,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Share this connection ID with the viewer:',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.blue),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  connectionId,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 2,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: connectionId));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Connection ID copied!')),
                    );
                  },
                ),
              ],
            ),
          ),
          if (offer != null) ...[
            const SizedBox(height: 16),
            const Text(
              'Offer (share with viewer):',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                jsonEncode({
                  'sdp': offer!.sdp,
                  'type': offer!.type,
                }),
                style: const TextStyle(fontSize: 10),
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(
                  text: jsonEncode({
                    'sdp': offer!.sdp,
                    'type': offer!.type,
                  }),
                ));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Offer copied!')),
                );
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy Offer'),
            ),
          ],
          if (iceCandidates.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'ICE Candidates (share with viewer):',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                jsonEncode(iceCandidates.map((c) => {
                  'candidate': c.candidate,
                  'sdpMid': c.sdpMid,
                  'sdpMLineIndex': c.sdpMLineIndex,
                }).toList()),
                style: const TextStyle(fontSize: 10),
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(
                  text: jsonEncode(iceCandidates.map((c) => {
                    'candidate': c.candidate,
                    'sdpMid': c.sdpMid,
                    'sdpMLineIndex': c.sdpMLineIndex,
                  }).toList()),
                ));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('ICE Candidates copied!')),
                );
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy ICE Candidates'),
            ),
          ],
        ],
      ),
    );
  }
}


