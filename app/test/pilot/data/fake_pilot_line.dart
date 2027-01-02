import 'dart:async';
import 'dart:convert';

import 'package:apollo/pilot/data/pilot_line.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/screen_share.dart';

final class FakePilotLine(final List<String> _steps) implements PilotLine {
  final reports = StreamController<PilotEvent>(sync: true);
  final levels = StreamController<double>(sync: true);
  final sent = <Object?>[];
  bool isMicrophoneOn = true;

  /// Null if it closes at once.
  Completer<void>? closing;

  @override
  Stream<PilotEvent> get events => reports.stream;

  @override
  Stream<Duration> get clock => const Stream.empty();

  @override
  Stream<double> get microphoneLevel => levels.stream;

  @override
  Future<String> offer() async => 'the offer';

  @override
  Future<void> accept(String answer) async => _steps.add('accept $answer');

  @override
  Future<void> send(String message) async => sent.add(jsonDecode(message));

  @override
  Future<void> setMicrophoneOn({required bool isOn}) async =>
      isMicrophoneOn = isOn;

  @override
  Future<void> close() async {
    await closing?.future;
    _steps.add('line closed');
  }
}

final class FakeScreenShare(final List<String> _steps) implements ScreenShare {
  final ended = StreamController<ScreenShareFailure>.broadcast(sync: true);

  /// The user answers the system's question.
  Future<String> Function() onStart = () async => 'the track';

  @override
  Stream<ScreenShareFailure> get ends => ended.stream;

  @override
  Future<PictureSize> sizeOf(String display) async =>
      (width: 5120, height: 2880);

  @override
  Future<String> start(String display, PictureSize size) {
    _steps.add('share $display');
    return onStart();
  }

  @override
  Future<void> sendSoon() async {}

  @override
  Future<void> stop() async => _steps.add('share stopped');
}
