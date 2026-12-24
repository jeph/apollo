import 'dart:async';
import 'dart:convert';

import 'package:apollo/live/data/voice_line.dart';

final class FakeVoiceLine implements VoiceLine {
  final _events = StreamController<LineEvent>(sync: true);

  final sent = <Object?>[];
  String? answer;
  bool isMicrophoneOn = false;
  bool isVoiceOn = true;
  bool isSilent = false;
  bool isClosed = false;
  int measurements = 0;
  double loudness = 0;

  /// The step that throws.
  String? brokenStep;

  void report(LineEvent event) => _events.add(event);

  void receive(Map<String, Object?> message) =>
      report(LineMessage(jsonEncode(message)));

  @override
  Stream<LineEvent> get events => _events.stream;

  @override
  Future<String> offer() async {
    _tryStep('offer');
    return 'the offer';
  }

  @override
  Future<void> accept(String answer) async {
    _tryStep('accept');
    this.answer = answer;
  }

  @override
  Future<void> setMicrophoneOn({required bool isOn}) async =>
      isMicrophoneOn = isOn;

  @override
  Future<void> setVoiceOn({required bool isOn}) async => isVoiceOn = isOn;

  @override
  Future<void> send(String message) async {
    _tryStep('send');
    sent.add(jsonDecode(message));
  }

  @override
  Future<double> microphoneLevel() async {
    _tryStep('microphoneLevel');
    measurements++;
    return loudness;
  }

  @override
  Future<void> silence() async => isSilent = true;

  @override
  Future<void> close() async {
    isClosed = true;
    _tryStep('close');
  }

  void _tryStep(String step) {
    if (step == brokenStep) throw VoiceLineException(step);
  }
}
