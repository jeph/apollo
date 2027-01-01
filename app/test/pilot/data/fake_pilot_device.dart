import 'dart:async';
import 'dart:convert';

import 'package:apollo/pilot/domain/pilot_device.dart';

final class FakePilotDevice implements PilotDevice {
  final _events = StreamController<PilotEvent>.broadcast(sync: true);

  Future<PilotOffer> Function() onOpen = () async =>
      (sdp: 'the offer', width: 720, height: 1600);
  Future<void> Function() onClose = () async {};

  /// Sending and muting throw this.
  PilotDeviceFailure? failure;
  final sent = <Object?>[];
  final mutes = <bool>[];
  String? answer;
  int openings = 0;
  int closings = 0;

  bool get isListenedTo => _events.hasListener;

  void report(PilotEvent event) => _events.add(event);

  void receive(Map<String, Object?> message) =>
      report(PilotMessage(jsonEncode(message)));

  @override
  Stream<PilotEvent> get events => _events.stream;

  @override
  Future<PilotOffer> open() {
    openings++;
    return onOpen();
  }

  @override
  Future<void> accept(String answer) async => this.answer = answer;

  @override
  Future<void> send(String message) async {
    if (failure case final failure?) throw failure;
    sent.add(jsonDecode(message));
  }

  @override
  Future<void> setMuted({required bool muted}) async {
    if (failure case final failure?) throw failure;
    mutes.add(muted);
  }

  @override
  Future<void> close() {
    closings++;
    return onClose();
  }
}
