import 'package:meta/meta.dart';

enum LiveMicrophoneRefusal { permission, inUse, call, background, unavailable }

/// A brief interruption, such as a phone call, ends by itself. After a lasting
/// one, such as a video, only [LiveMicrophone.resume] takes audio back.
enum LiveInterruption { brief, lasting }

@immutable
sealed class LiveMicrophoneEvent {
  const new();
}

final class LiveMicrophoneStarted extends LiveMicrophoneEvent {
  const new();
}

final class LiveMicrophoneRefused extends LiveMicrophoneEvent {
  const new(this.reason);

  final LiveMicrophoneRefusal reason;

  @override
  bool operator ==(Object other) =>
      other is LiveMicrophoneRefused && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}

final class LiveMicrophoneInterrupted extends LiveMicrophoneEvent {
  const new(this.interruption);

  final LiveInterruption interruption;

  @override
  bool operator ==(Object other) =>
      other is LiveMicrophoneInterrupted && interruption == other.interruption;

  @override
  int get hashCode => interruption.hashCode;
}

final class LiveMicrophoneResumed extends LiveMicrophoneEvent {
  const new();
}

/// The user hung up from the notification, or Android ended the service.
final class LiveHangUpRequested extends LiveMicrophoneEvent {
  const new();
}

abstract interface class LiveMicrophone {
  /// Starts when subscribed. A refusal closes the stream.
  ///
  /// Voice messages stay blocked until the subscription is cancelled, so stop
  /// recording before that.
  Stream<LiveMicrophoneEvent> hold();

  Future<void> resume();
}
