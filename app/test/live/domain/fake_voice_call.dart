import 'dart:async';

import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

final class FakeVoiceCall implements VoiceCall {
  final _events = StreamController<VoiceEvent>(sync: true);
  final _microphoneLevel = StreamController<double>.broadcast(sync: true);
  final _voiceLevel = StreamController<double>.broadcast(sync: true);

  bool isStarted = false;
  bool isMuted = false;
  bool isAudible = true;

  /// Muting throws this.
  Exception? brokenMute;
  int hangUps = 0;
  final List<Telling> tellings = [];
  final List<Telling> notedRests = [];
  final List<String> notes = [];
  final List<String> typedNotes = [];
  final List<ScreenReport> screenReports = [];
  Future<void> Function() freeMicrophone = () async {};

  bool get isListenedTo => _events.hasListener;

  void emit(VoiceEvent event) => _events.add(event);

  void hearMicrophone(double level) => _microphoneLevel.add(level);

  void hearVoice(double level) => _voiceLevel.add(level);

  @override
  Stream<VoiceEvent> start() {
    isStarted = true;
    return _events.stream;
  }

  @override
  Stream<double> get microphoneLevel => _microphoneLevel.stream;

  @override
  Stream<double> get voiceLevel => _voiceLevel.stream;

  @override
  Future<void> setMuted({required bool muted}) async {
    if (brokenMute case final error?) throw error;
    isMuted = muted;
  }

  @override
  Future<void> setAudible({required bool audible}) async => isAudible = audible;

  @override
  Future<void> say(Telling telling) async => tellings.add(telling);

  @override
  Future<void> noteRest(Telling telling) async => notedRests.add(telling);

  @override
  Future<void> note(String text) async => notes.add(text);

  @override
  Future<void> noteTyped(String text) async => typedNotes.add(text);

  @override
  Future<void> noteScreen(ScreenReport report) async =>
      screenReports.add(report);

  @override
  Future<void> hangUp() {
    hangUps++;
    return freeMicrophone();
  }
}
