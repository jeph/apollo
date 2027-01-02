import 'dart:async';

import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/services.dart';

/// Computers let apps hear and speak side by side, so nothing interrupts it.
/// WebRTC opens the microphone.
final class const DesktopLiveMicrophone(
  final DesktopMicrophone _device,
  final Microphone _microphone, {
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
      if (refusal == null) {
        events.add(const LiveMicrophoneStarted());
      } else {
        _refuse(events, refusal);
      }
    };
    return events.stream;
  }

  @override
  Future<void> resume() async {}

  Future<LiveMicrophoneRefusal?> _prepare() async {
    try {
      if (!await _device.isAllowed()) return LiveMicrophoneRefusal.permission;
      if (!await _device.isConnected()) {
        return LiveMicrophoneRefusal.unavailable;
      }
      await _pausePlayback();
      return null;
    } on PlatformException {
      return LiveMicrophoneRefusal.unavailable;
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
