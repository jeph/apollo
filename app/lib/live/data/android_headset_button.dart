import 'dart:async';

import 'package:apollo/live/domain/headset_button.dart';
import 'package:flutter/services.dart';

final class AndroidHeadsetButton(final MethodChannel _channel)
    implements HeadsetButton, HeadsetSetup {
  late final _events = StreamController<HeadsetEvent>.broadcast(
    sync: true,
    onListen: () => unawaited(_listen()),
    onCancel: () => _channel.setMethodCallHandler(null),
  );

  @override
  Stream<HeadsetEvent> get events => _events.stream;

  @override
  Future<void> playListening() => _invoke('playListening');

  @override
  Future<void> close({required bool hasFailed}) => _invoke('close', hasFailed);

  @override
  Future<HeadsetSettings> load() => _settings('settings');

  @override
  Future<HeadsetSettings> turnOn() => _settings('turnOn');

  @override
  String get refusalHelp =>
      'Allow “Nearby devices” under Permissions in Android’s settings.';

  @override
  Future<HeadsetSettings> turnOff() => _settings('turnOff');

  @override
  Future<HeadsetSettings> setWorksLocked({required bool worksLocked}) =>
      _settings('setWorksLocked', worksLocked);

  Future<void> _listen() async {
    _channel.setMethodCallHandler(_receive);
    if (await _invoke('listen') == true) _events.add(HeadsetEvent.pressed);
  }

  Future<void> _receive(MethodCall call) async {
    final event = HeadsetEvent.values.asNameMap()[call.method];
    if (event != null) _events.add(event);
  }

  Future<HeadsetSettings> _settings(String method, [Object? argument]) async =>
      switch (await _invoke(method, argument)) {
        {'isOn': final bool isOn, 'worksLocked': final bool worksLocked} => (
          isOn: isOn,
          worksLocked: worksLocked,
        ),
        _ => throw HeadsetFailure.failed,
      };

  Future<Object?> _invoke(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, argument);
    } on PlatformException {
      throw HeadsetFailure.failed;
    }
  }
}
