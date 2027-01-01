import 'dart:async';

import 'package:apollo/live/domain/headset_button.dart';

final class FakeHeadset implements HeadsetButton, HeadsetSetup {
  final _events = StreamController<HeadsetEvent>.broadcast(sync: true);
  bool _isOpen = false;

  /// What the user hears in the headset.
  final List<String> sounds = [];
  HeadsetSettings settings = defaultHeadsetSettings;
  bool isAllowed = true;

  void press() {
    _isOpen = true;
    _events.add(HeadsetEvent.pressed);
  }

  void release() {
    if (_isOpen) sounds.add('ended');
    _isOpen = false;
    _events.add(HeadsetEvent.released);
  }

  @override
  Stream<HeadsetEvent> get events => _events.stream;

  @override
  Future<void> playListening() async => sounds.add('listening');

  @override
  Future<void> close({required bool hasFailed}) async {
    if (!_isOpen) return;
    _isOpen = false;
    sounds.add(hasFailed ? 'problem' : 'ended');
  }

  @override
  Future<HeadsetSettings> load() async => settings;

  @override
  Future<HeadsetSettings> turnOn() async =>
      settings = (isOn: isAllowed, worksLocked: settings.worksLocked);

  @override
  String get refusalHelp =>
      'Allow “Nearby devices” under Permissions in Android’s settings.';

  @override
  Future<HeadsetSettings> turnOff() async =>
      settings = (isOn: false, worksLocked: settings.worksLocked);

  @override
  Future<HeadsetSettings> setWorksLocked({required bool worksLocked}) async =>
      settings = (isOn: settings.isOn, worksLocked: worksLocked);
}
