import 'dart:async';

import 'package:apollo/live/domain/live_microphone.dart';

final class FakeLiveMicrophone implements LiveMicrophone {
  StreamController<LiveMicrophoneEvent>? _held;

  /// What the microphone answers when it is asked for. Null while Android
  /// takes its time.
  LiveMicrophoneEvent? answer = const LiveMicrophoneStarted();
  Future<void> Function() release = () async {};
  int holds = 0;
  int resumes = 0;
  bool? listensThroughout;

  bool get isHeld => _held != null;

  void emit(LiveMicrophoneEvent event) => _held!.add(event);

  @override
  Stream<LiveMicrophoneEvent> hold({required bool listensThroughout}) {
    holds++;
    this.listensThroughout = listensThroughout;
    final events = StreamController<LiveMicrophoneEvent>(sync: true);
    events
      ..onListen = () {
        _held = events;
        if (answer case final event?) scheduleMicrotask(() => _answer(event));
      }
      ..onCancel = () async {
        await release();
        _held = null;
      };
    return events.stream;
  }

  void _answer(LiveMicrophoneEvent event) {
    _held?.add(event);
    if (event is LiveMicrophoneRefused) unawaited(_held?.close());
  }

  @override
  Future<void> resume() async => resumes++;
}
