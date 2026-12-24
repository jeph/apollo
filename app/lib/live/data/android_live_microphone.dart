import 'dart:async';

import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/services.dart';

final class AndroidLiveMicrophone implements LiveMicrophone {
  new(this._channel, this._microphone, {required this._pausePlayback}) {
    _channel.setMethodCallHandler(_receive);
  }

  final MethodChannel _channel;
  final Microphone _microphone;
  final Future<void> Function() _pausePlayback;
  StreamController<LiveMicrophoneEvent>? _held;

  @override
  Stream<LiveMicrophoneEvent> hold() {
    final events = StreamController<LiveMicrophoneEvent>();
    events.onListen = () async {
      final claim = _microphone.claim(MicrophoneUse.live);
      if (claim == null) {
        _refuse(events, LiveMicrophoneRefusal.inUse);
        return;
      }
      _held = events;
      events.onCancel = () async {
        try {
          await _release(events);
        } finally {
          claim.release();
        }
      };
      final refusal = await _start(events);
      if (_held != events) return;
      if (refusal == null) {
        events.add(const LiveMicrophoneStarted());
        return;
      }
      _held = null;
      _refuse(events, refusal);
    };
    return events.stream;
  }

  @override
  Future<void> resume() => _channel.invokeMethod<void>('resume');

  Future<LiveMicrophoneRefusal?> _start(
    StreamController<LiveMicrophoneEvent> events,
  ) async {
    try {
      await _pausePlayback();
      if (_held != events) return null;
      final reason = await _channel.invokeMethod<String>('start');
      if (reason == null) return null;
      return LiveMicrophoneRefusal.values.asNameMap()[reason] ??
          LiveMicrophoneRefusal.unavailable;
    } on MissingPluginException {
      return LiveMicrophoneRefusal.unavailable;
    } on PlatformException {
      return LiveMicrophoneRefusal.unavailable;
    }
  }

  Future<void> _release(StreamController<LiveMicrophoneEvent> events) async {
    if (_held != events) return;
    _held = null;
    await _channel.invokeMethod<void>('stop');
  }

  void _refuse(
    StreamController<LiveMicrophoneEvent> events,
    LiveMicrophoneRefusal reason,
  ) {
    events.add(LiveMicrophoneRefused(reason));
    unawaited(events.close());
  }

  Future<void> _receive(MethodCall call) async {
    switch ((call.method, call.arguments)) {
      case ('interrupted', final String name):
        if (LiveInterruption.values.asNameMap()[name]
            case final interruption?) {
          _held?.add(LiveMicrophoneInterrupted(interruption));
        }
      case ('resumed', null):
        _held?.add(const LiveMicrophoneResumed());
      case ('hungUp', null):
        _held?.add(const LiveHangUpRequested());
    }
  }
}
