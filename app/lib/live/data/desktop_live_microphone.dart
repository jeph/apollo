import 'dart:async';

import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/services.dart';

/// Computers let apps hear and speak side by side, so other apps never
/// interrupt it. WebRTC opens the microphone.
final class const DesktopLiveMicrophone(
  final DesktopMicrophone _device,
  final Microphone _microphone,

  /// Sends `ready` once the microphone can open, `changed` when the computer
  /// uses another microphone or speaker, and `lost` once nothing comes from
  /// the microphone any more.
  final EventChannel _watch, {
  required final Future<void> Function() _pausePlayback,
}) implements LiveMicrophone {
  @override
  Stream<LiveMicrophoneEvent> hold({required bool listensThroughout}) {
    final events = StreamController<LiveMicrophoneEvent>();
    events.onListen = () async {
      final claim = _microphone.claim(MicrophoneUse.live);
      if (claim == null) {
        _refuse(events, LiveMicrophoneRefusal.inUse);
        return;
      }
      events.onCancel = claim.release;
      final refusal = await _prepare();
      if (!events.hasListener) return;
      if (refusal != null) return _refuse(events, refusal);
      final watching = _watch.receiveBroadcastStream().listen((event) async {
        if (event == 'ready') return events.add(const LiveMicrophoneStarted());
        final reason = await _isMissing()
            ? LiveMicrophoneRefusal.missing
            : event == 'changed'
            ? LiveMicrophoneRefusal.changed
            : LiveMicrophoneRefusal.unavailable;
        if (events.hasListener) events.add(LiveMicrophoneRefused(reason));
      });
      events.onCancel = () async {
        await watching.cancel();
        claim.release();
      };
    };
    return events.stream;
  }

  @override
  Future<void> resume() async {}

  Future<LiveMicrophoneRefusal?> _prepare() async {
    try {
      if (!await _device.isAllowed()) return LiveMicrophoneRefusal.permission;
      if (!await _device.isConnected()) return LiveMicrophoneRefusal.missing;
      await _pausePlayback();
      return null;
    } on PlatformException {
      return LiveMicrophoneRefusal.unavailable;
    }
  }

  Future<bool> _isMissing() async {
    try {
      return !await _device.isConnected();
    } on PlatformException {
      // The system fails as the microphone does.
      return false;
    }
  }

  void _refuse(
    StreamController<LiveMicrophoneEvent> events,
    LiveMicrophoneRefusal reason,
  ) {
    events.add(LiveMicrophoneRefused(reason));
    unawaited(events.close());
  }
}
