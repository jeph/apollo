import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

/// The size is that of the video of the screen, in pixels.
typedef PilotOffer = ({String sdp, int width, int height});

enum PilotDeviceFailure implements Exception, LoggableError {
  /// The system doesn't let Apollo use the device.
  controlOff,
  unavailable;

  @override
  String get logDetail => name;
}

@immutable
sealed class const PilotEvent();

/// The user lets Skydive see the screen. Before that, it can't see, hear or do
/// anything.
final class const PilotShared() extends PilotEvent;

/// The user keeps the screen to themselves.
final class const PilotRefused() extends PilotEvent;

/// The user stopped sharing the screen in the system's own menu.
final class const PilotUnshared() extends PilotEvent;

/// Skydive's display is gone or has another size.
final class const PilotDisplayChanged() extends PilotEvent;

/// The system doesn't let Apollo use the device any more.
final class const PilotControlLost() extends PilotEvent;

/// Also reported when an interrupted connection is back.
final class const PilotConnected() extends PilotEvent;

/// The connection may come back by itself.
final class const PilotInterrupted() extends PilotEvent;

final class const PilotClosed() extends PilotEvent;

/// Something from OpenAI that the device's side doesn't handle itself.
final class const PilotMessage(final String text)
    extends PilotEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [text];
}

/// Skydive has written this on the screen.
final class const PilotSaid(final String text)
    extends PilotEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [text];
}

/// Skydive did something on the device.
final class const PilotActed() extends PilotEvent;

/// How loud the user is, from 0 to 1.
final class const PilotLevel(final double level)
    extends PilotEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [level];
}

/// The user took the device back or left it, or Skydive hung up.
final class const PilotStopped() extends PilotEvent;

/// Streams the screen and the microphone of this device to Skydive and does
/// what it wants on the device. One call at a time. Every command can throw a
/// [PilotDeviceFailure].
abstract interface class PilotDevice() {
  /// Drops what happens while nobody listens.
  Stream<PilotEvent> get events;

  /// The user is asked meanwhile whether to share the screen. The answer comes
  /// as [PilotShared] or [PilotRefused].
  Future<PilotOffer> open();

  Future<void> accept(String answer);

  Future<void> send(String message);

  Future<void> setMuted({required bool muted});

  /// Also gives up on [open]. Does nothing when nothing is open.
  Future<void> close();
}
