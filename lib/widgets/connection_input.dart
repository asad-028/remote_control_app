import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ConnectionInputDialog extends StatefulWidget {
  final String connectionId;

  const ConnectionInputDialog({
    super.key,
    required this.connectionId,
  });

  @override
  State<ConnectionInputDialog> createState() => _ConnectionInputDialogState();
}

class _ConnectionInputDialogState extends State<ConnectionInputDialog> {
  final TextEditingController _offerController = TextEditingController();
  final TextEditingController _iceCandidatesController = TextEditingController();
  bool _remoteControlEnabled = false;

  @override
  void dispose() {
    _offerController.dispose();
    _iceCandidatesController.dispose();
    super.dispose();
  }

  void _pasteFromClipboard(TextEditingController controller) async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboardData != null) {
      controller.text = clipboardData.text ?? '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Enter Connection Details'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Connection ID: ${widget.connectionId}'),
            const SizedBox(height: 16),
            const Text('Offer (from host):'),
            const SizedBox(height: 8),
            TextField(
              controller: _offerController,
              maxLines: 5,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.paste),
                  onPressed: () => _pasteFromClipboard(_offerController),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text('ICE Candidates (from host):'),
            const SizedBox(height: 8),
            TextField(
              controller: _iceCandidatesController,
              maxLines: 5,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.paste),
                  onPressed: () => _pasteFromClipboard(_iceCandidatesController),
                ),
              ),
            ),
            const SizedBox(height: 16),
            CheckboxListTile(
              title: const Text('Remote Control Enabled'),
              value: _remoteControlEnabled,
              onChanged: (value) {
                setState(() {
                  _remoteControlEnabled = value ?? false;
                });
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            if (_offerController.text.isNotEmpty &&
                _iceCandidatesController.text.isNotEmpty) {
              Navigator.of(context).pop({
                'offer': _offerController.text,
                'iceCandidates': _iceCandidatesController.text,
                'remoteControlEnabled': _remoteControlEnabled,
              });
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Please enter both offer and ICE candidates'),
                ),
              );
            }
          },
          child: const Text('Connect'),
        ),
      ],
    );
  }
}


