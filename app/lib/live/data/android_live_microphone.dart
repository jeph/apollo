import 'dart:async';

import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/services.dart';

const _unavailable = LiveMicrophoneRefused(LiveMicrophoneRefusal.unavailable);

final class AndroidLiveMicrophone(
  final MethodChannel _channel,
  final Microphone _microphone, {
  required final Future<void> Function() _pausePlayback,
}) implements LiveMicrophone {
  this {
    _channel.setMethodCallHandler(_receive);
  }

  StreamController<LiveMicrophoneEvent>? _held;

  @override
  Stream<LiveMicrophoneEvent> hold({required bool listensThroughout}) {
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
      final event = await _start(events, listensThroughout: listensThroughout);
      if (_held != events) return;
      if (event case LiveMicrophoneRefused(:final reason)) {
        _held = null;
        _refuse(events, reason);
        return;
      }
      events.add(event);
    };
    return events.stream;
  }

  @override
  Future<void> resume() => _channel.invokeMethod<void>('resume');

  Future<LiveMicrophoneEvent> _start(
    StreamController<LiveMicrophoneEvent> events, {
    required bool listensThroughout,
  }) async {
    try {
      await _pausePlayback();
      if (_held != events) return _unavailable;
      return switch (await _channel.invokeMethod<String>(
        'start',
        listensThroughout,
      )) {
        null => const LiveMicrophoneStarted(),
        'opening' => const LiveMicrophoneOpening(),
        final reason => LiveMicrophoneRefused(
          LiveMicrophoneRefusal.values.asNameMap()[reason] ??
              LiveMicrophoneRefusal.unavailable,
        ),
      };
    } on PlatformException {
      return _unavailable;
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
      case ('opened', null):
        _held?.add(const LiveMicrophoneStarted());
      case ('failed', null):
        final events = _held;
        _held = null;
        if (events != null) _refuse(events, _unavailable.reason);
      case ('interrupted', null):
        _held?.add(const LiveMicrophoneInterrupted());
      case ('resumed', null):
        _held?.add(const LiveMicrophoneResumed());
      case ('hungUp', null):
        _held?.add(const LiveHangUpRequested());
    }
  }
}
