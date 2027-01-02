import 'package:apollo/pilot/domain/pilot_device.dart';

/// The connection to Skydive: the screen and the microphone go out, and what
/// Skydive wants comes in. Every command can throw a [PilotDeviceFailure].
abstract interface class PilotLine() {
  /// [PilotConnected], [PilotInterrupted], [PilotClosed] and [PilotMessage].
  Stream<PilotEvent> get events;

  /// What WebRTC's clock shows at that moment, or showed shortly before, as
  /// Unix time. Skydive dates its pictures with this clock, which is set once
  /// and stands still while the computer sleeps.
  Stream<Duration> get clock;

  /// How loud the user is, from 0 to 1.
  Stream<double> get microphoneLevel;

  Future<String> offer();

  Future<void> accept(String answer);

  /// Does nothing without a connection.
  Future<void> send(String message);

  Future<void> setMicrophoneOn({required bool isOn});

  Future<void> close();
}
