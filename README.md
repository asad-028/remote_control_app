# 🖥️ Remote Desktop Control

A Flutter app for remote desktop control with screen sharing and remote control capabilities. This native mobile app solves the limitation of mobile browsers that cannot share screens due to Android/iOS restrictions.

## Features

- **📱 Host Mode (Tablet)**: Share your screen and allow remote control
- **💻 Viewer Mode (Desktop)**: Connect to and control a remote device
- **🎮 Remote Control**: Click, drag, scroll, and interact with remote devices
- **🔐 Secure Connection**: Uses WebRTC for peer-to-peer connections
- **📱 Native Mobile Support**: Works on Android and iOS with native screen capture

## How It Works

### Host (Tablet) Mode
1. Open the app and select "Host (Tablet)"
2. Toggle "Allow Remote Control" if you want the viewer to control your device
3. Click "Start Sharing" to generate a connection ID
4. Share the connection ID, offer, and ICE candidates with the viewer
5. Wait for the viewer to send back their answer
6. Your screen is now being shared and can be controlled (if enabled)

### Viewer (Desktop) Mode
1. Open the app and select "Viewer (Desktop)"
2. Enter the connection ID from the host
3. Paste the offer and ICE candidates from the host
4. Send your answer back to the host
5. You can now see and control (if enabled) the remote screen

## Installation

1. Clone this repository
2. Install dependencies:
   ```bash
   flutter pub get
   ```
3. Run the app:
   ```bash
   flutter run
   ```

## Permissions

### Android
The app requires the following permissions:
- `INTERNET` - For network connections
- `RECORD_AUDIO` - For WebRTC audio (if needed)
- `CAMERA` - For WebRTC video
- `FOREGROUND_SERVICE` - For screen capture service
- `FOREGROUND_SERVICE_MEDIA_PROJECTION` - For screen recording

### iOS
The app requires:
- Screen Recording permission (granted when first starting screen capture)
- Network access permissions

## Technical Details

- **WebRTC**: Uses `flutter_webrtc` for peer-to-peer connections
- **Screen Capture**: Uses native MediaProjection API (Android) and ReplayKit (iOS)
- **Signaling**: Currently uses manual copy-paste of SDP offers/answers (can be upgraded to WebSocket/Firebase)

## Limitations

- Currently uses manual signaling (copy-paste of connection details)
- For production use, implement a proper signaling server (WebSocket, Firebase, etc.)
- Remote control events are sent but need to be implemented on the host side to simulate touches

## Future Improvements

- [ ] Implement WebSocket signaling server
- [ ] Add data channel for remote control events
- [ ] Implement touch event simulation on host device
- [ ] Add connection status indicators
- [ ] Improve error handling and reconnection logic
- [ ] Add audio support
- [ ] Optimize video quality and frame rate

## Dependencies

- `flutter_webrtc`: ^0.11.6 - WebRTC implementation
- `http`: ^1.2.0 - HTTP client
- `uuid`: ^4.3.3 - UUID generation
- `permission_handler`: ^11.3.0 - Permission handling

## License

This project is open source and available for use.