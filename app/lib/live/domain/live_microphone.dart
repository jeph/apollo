import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum LiveMicrophoneRefusal { permission, inUse, call, unavailable }

@immutable
sealed class const LiveMicrophoneEvent();

/// The call may connect, but the microphone of the headset isn't open yet.
/// [LiveMicrophoneStarted] or [LiveMicrophoneRefused] follows.
final class const LiveMicrophoneOpening() extends LiveMicrophoneEvent;

final class const LiveMicrophoneStarted() extends LiveMicrophoneEvent;

final class const LiveMicrophoneRefused(final LiveMicrophoneRefusal reason)
    extends LiveMicrophoneEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [reason];
}

/// It ends by itself once the other app gives audio back. Some never do, so
/// [LiveMicrophone.resume] takes it back from anything but a phone call.
final class const LiveMicrophoneInterrupted() extends LiveMicrophoneEvent;

final class const LiveMicrophoneResumed() extends LiveMicrophoneEvent;

/// The user hung up from the notification, or Android ended the service.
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
