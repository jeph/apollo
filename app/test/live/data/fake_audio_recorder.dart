import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

/// A system that asks once, and the recorders that ask it.
final class FakeRecorderSystem {
  bool? isAllowed;
  bool answer = true;
  int questions = 0;
  int openRecorders = 0;
  List<InputDevice> devices = const [InputDevice(id: 'a', label: 'Built-in')];
  PlatformException? failure;

  AudioRecorder createRecorder() {
    openRecorders++;
    return _Recorder(this);
  }
}

final class _Recorder(final FakeRecorderSystem _system)
    extends Fake
    implements AudioRecorder {
  @override
  Future<bool> hasPermission({bool request = true}) async {
    if (_system.failure case final failure?) throw failure;
    if (request && _system.isAllowed == null) {
      _system
        ..questions += 1
        ..isAllowed = _system.answer;
    }
    return _system.isAllowed ?? false;
  }

  @override
  Future<List<InputDevice>> listInputDevices() async => _system.devices;

  @override
  Future<void> dispose() async => _system.openRecorders--;
}
