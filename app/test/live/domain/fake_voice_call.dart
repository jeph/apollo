import 'dart:async';

import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

final class FakeVoiceCall implements VoiceCall {
  final _events = StreamController<VoiceEvent>(sync: true);

  bool isStarted = false;
  bool isMuted = false;
  int hangUps = 0;
  Future<void> Function() freeMicrophone = () async {};

  bool get isListenedTo => _events.hasListener;

  void emit(VoiceEvent event) => _events.add(event);

  void fail(Exception error) => _events.addError(error);

  void close() => unawaited(_events.close());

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
  Future<void> hangUp() {
    hangUps++;
    return freeMicrophone();
  }
}
