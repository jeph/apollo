import 'package:record/record.dart';

/// What the system says about the microphone. Windows allows it to every app
/// that isn't from its store, unless the user turned it off for all of them.
final class const DesktopMicrophone(
  final AudioRecorder Function() _createRecorder,
) {
  Future<bool> isAllowed() =>
      _ask((recorder) => recorder.hasPermission(request: false));

  /// The system asks the user only once, and then repeats their answer.
  Future<bool> request() => _ask((recorder) => recorder.hasPermission());

  /// A Mac mini has no microphone of its own.
  Future<bool> isConnected() async =>
      (await _ask((recorder) => recorder.listInputDevices())).isNotEmpty;

  Future<T> _ask<T>(Future<T> Function(AudioRecorder recorder) question) async {
    final recorder = _createRecorder();
    try {
      return await question(recorder);
    } finally {
      await recorder.dispose();
    }
  }
}
