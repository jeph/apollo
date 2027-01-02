import 'dart:async';

import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:flutter/services.dart';

final class AndroidPilotDevice(
  final MethodChannel _channel, {

  /// The device's side of the call needs it.
  required final Future<void> Function() _prepareWebRtc,
}) implements PilotDevice {
  this {
    _channel.setMethodCallHandler(_receive);
  }

  final _events = StreamController<PilotEvent>.broadcast(sync: true);

  @override
  Stream<PilotEvent> get events => _events.stream;

  @override
  Future<PilotOffer> open() async {
    await _prepareWebRtc();
    return switch (await _invoke('open')) {
      {
        'sdp': final String sdp,
        'width': final int width,
        'height': final int height,
      } =>
        (sdp: sdp, width: width, height: height),
      _ => throw PilotDeviceFailure.unavailable,
    };
  }

  @override
  Future<void> accept(String answer) => _invoke('accept', answer);

  @override
  Future<void> send(String message) => _invoke('send', message);

  @override
  Future<void> setMuted({required bool muted}) => _invoke('setMuted', muted);

  @override
  Future<void> close() => _invoke('close');

  Future<void> _receive(MethodCall call) async {
    final event = switch ((call.method, call.arguments)) {
      ('shared', _) => const PilotShared(),
      ('refused', _) => const PilotRefused(),
      ('connected', _) => const PilotConnected(),
      ('interrupted', _) => const PilotInterrupted(),
      ('controlOff', _) => const PilotControlLost(),
      ('closed', _) => const PilotClosed(),
      ('message', final String text) => PilotMessage(text),
      ('said', final String text) => PilotSaid(text),
      ('acted', _) => const PilotActed(),
      ('level', final double level) => PilotLevel(level),
      ('stopped', _) => const PilotStopped(),
      _ => null,
    };
    if (event != null) _events.add(event);
  }

  Future<Object?> _invoke(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, argument);
    } on PlatformException catch (error) {
      throw PilotDeviceFailure.values.asNameMap()[error.code] ??
          PilotDeviceFailure.unavailable;
    }
  }
}
