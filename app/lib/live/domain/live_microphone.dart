import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum LiveMicrophoneRefusal {
  permission,
  inUse,
  call,

  /// No microphone is connected.
  missing,

  /// The system uses another microphone or speaker now.
  changed,
  unavailable,
}

@immutable
sealed class const LiveMicrophoneEvent();

/// The call may connect, but the microphone isn't open yet, as with some
/// headsets.
/// [LiveMicrophoneStarted] or [LiveMicrophoneRefused] follows.
final class const LiveMicrophoneOpening() extends LiveMicrophoneEvent;

final class const LiveMicrophoneStarted() extends LiveMicrophoneEvent;

final class const LiveMicrophoneRefused(final LiveMicrophoneRefusal reason)
    extends LiveMicrophoneEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [reason];
}

/// Another app or a phone call took the sound, where the system tells. It ends
/// by itself once the sound is given back. Some apps never do that, so
/// [LiveMicrophone.resume] takes it back from anything but a phone call.
final class const LiveMicrophoneInterrupted() extends LiveMicrophoneEvent;

final class const LiveMicrophoneResumed() extends LiveMicrophoneEvent;

/// The user hung up where the system shows the call, or the system ended it.
final class const LiveHangUpRequested() extends LiveMicrophoneEvent;

abstract interface class LiveMicrophone() {
  /// Starts when subscribed. A refusal closes the stream.
  ///
  /// Voice messages stay blocked until the subscription is cancelled, so stop
  /// recording before that. If it [listensThroughout], neither other apps nor
  /// phone calls interrupt it.
  Stream<LiveMicrophoneEvent> hold({required bool listensThroughout});

  Future<void> resume();
}
