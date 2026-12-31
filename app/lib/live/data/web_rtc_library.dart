import 'package:flutter_webrtc/flutter_webrtc.dart';

/// WARP saves round trips, and either side can do without it.
const _settings = {'enableWARP': true};

/// Counts for every connection of the app, whichever comes first.
Future<void> prepareWebRtc() => WebRTC.initialize(options: _settings);
