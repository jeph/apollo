import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// WARP saves round trips, and either side can do without it.
const _settings = {'enableWARP': true};

/// The device finds a new way to the provider by itself after a change of
/// network. The offer needs no addresses, because the provider only answers.
const webRtcConnectionSettings = {
  'sdpSemantics': 'unified-plan',
  'bundlePolicy': 'max-bundle',
  'continualGatheringPolicy': 'gather_continually',
};

/// Counts for every connection of the app, whichever comes first.
Future<void> prepareWebRtc() => WebRTC.initialize(options: _settings);

/// Throws [failure] if the library fails, which throws text as well as
/// exceptions.
Future<T> askWebRtc<T>(Exception failure, Future<T> Function() question) async {
  try {
    return await question();
  } on String {
    throw failure;
  } on PlatformException {
    throw failure;
  }
}
