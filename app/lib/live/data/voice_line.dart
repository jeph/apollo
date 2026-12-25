import 'package:apollo/config/domain/app_logger.dart';
import 'package:meta/meta.dart';

@immutable
sealed class const LineEvent();

/// Also reported when an interrupted line is back.
final class const LineConnected() extends LineEvent;

/// The line may come back by itself.
final class const LineInterrupted() extends LineEvent;

final class const LineClosed() extends LineEvent;

final class const LineMessage(final String text) extends LineEvent;

/// The sound and messages of one call. Every command can throw a
/// [VoiceLineException].
abstract interface class VoiceLine() {
  /// Has one listener, and keeps what happens before it listens.
  Stream<LineEvent> get events;

  Future<String> offer();

  /// Starts to record and play.
  Future<void> accept(String answer);

  /// Sends silence while off, because the provider can end a call that sends
  /// nothing.
  Future<void> setMicrophoneOn({required bool isOn});

  /// Can be called before the voice is there.
  Future<void> setVoiceOn({required bool isOn});

  Future<void> send(String message);

  /// How loud the user is, from 0 to 1, twenty times a second. Lasting silence
  /// is told once.
  Stream<double> get microphoneLevel;

  /// How loud the voice is, in the same way.
  Stream<double> get voiceLevel;

  /// Sends and plays only silence from now on.
  Future<void> silence();

  /// The microphone is free when this completes, even with an error.
  Future<void> close();
}

/// Leaves out what the library said, which can contain addresses.
final class const VoiceLineException(final String step)
    implements Exception, LoggableError {
  @override
  String get logDetail => step;

  @override
  String toString() => 'VoiceLineException: $step';
}
