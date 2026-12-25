import 'package:meta/meta.dart';

enum LiveMicrophoneRefusal { permission, inUse, call, unavailable }

@immutable
sealed class const LiveMicrophoneEvent();

final class const LiveMicrophoneStarted() extends LiveMicrophoneEvent;

final class const LiveMicrophoneRefused(final LiveMicrophoneRefusal reason)
    extends LiveMicrophoneEvent {
  @override
  bool operator ==(Object other) =>
      other is LiveMicrophoneRefused && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}

/// A brief interruption, such as a phone call, ends by itself. After a lasting
/// one, such as a video, only [LiveMicrophone.resume] takes audio back.
final class const LiveMicrophoneInterrupted() extends LiveMicrophoneEvent;

final class const LiveMicrophoneResumed() extends LiveMicrophoneEvent;

/// The user hung up from the notification, or Android ended the service.
final class const LiveHangUpRequested() extends LiveMicrophoneEvent;

abstract interface class LiveMicrophone() {
  /// Starts when subscribed. A refusal closes the stream.
  ///
  /// Voice messages stay blocked until the subscription is cancelled, so stop
  /// recording before that.
  Stream<LiveMicrophoneEvent> hold();

  Future<void> resume();
}
