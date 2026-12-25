import 'dart:async';
import 'dart:convert';

import 'package:apollo/live/data/voice_line.dart';

final class FakeVoiceLine implements VoiceLine {
  final _events = StreamController<LineEvent>(sync: true);
  final _microphoneLevel = StreamController<double>.broadcast(sync: true);
  final _voiceLevel = StreamController<double>.broadcast(sync: true);

  final sent = <Object?>[];
  String? answer;
  bool isMicrophoneOn = false;
  bool isVoiceOn = true;
  bool isSilent = false;
  bool isClosed = false;

  /// The step that throws.
  String? brokenStep;

  bool get isMeasuring =>
      _microphoneLevel.hasListener || _voiceLevel.hasListener;

  void report(LineEvent event) => _events.add(event);

  void hearMicrophone(double level) => _microphoneLevel.add(level);

  void hearVoice(double level) => _voiceLevel.add(level);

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
  Stream<double> get microphoneLevel => _microphoneLevel.stream;

  @override
  Stream<double> get voiceLevel => _voiceLevel.stream;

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
