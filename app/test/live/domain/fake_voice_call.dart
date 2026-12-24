import 'dart:async';

import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

final class FakeVoiceCall implements VoiceCall {
  final _events = StreamController<VoiceEvent>(sync: true);

  bool isStarted = false;
  bool isMuted = false;
  bool isHungUp = false;

  void emit(VoiceEvent event) => _events.add(event);

  @override
  Stream<VoiceEvent> start() {
    isStarted = true;
    return _events.stream;
  }

  @override
  Stream<double> get microphoneLevel => const Stream.empty();

  @override
  Future<void> setMuted({required bool muted}) async => isMuted = muted;

  @override
  Future<void> say(String result, {String? requestId}) async {}

  @override
  Future<void> note(String text, {String? requestId}) async {}

  @override
  Future<void> hangUp() async => isHungUp = true;
}
