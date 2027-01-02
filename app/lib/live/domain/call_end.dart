import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

@immutable
sealed class const CallEnd();

final class const HungUp() extends CallEnd;

final class const WentQuiet(final Duration quietTime)
    extends CallEnd
    with ValueEquality {
  @override
  List<Object?> get fields => [quietTime];
}

final class const ConnectionLost() extends CallEnd;

final class const TimeLimitReached() extends CallEnd;

/// The call never started, because the system or another part of Apollo didn't
/// let it have the microphone.
final class const MicrophoneRefused(final LiveMicrophoneRefusal reason)
    extends CallEnd
    with ValueEquality {
  @override
  List<Object?> get fields => [reason];
}

/// The system doesn't let Pilot use the device yet.
final class const DeviceControlOff() extends CallEnd;

/// The user didn't let Pilot see the screen.
final class const ScreenNotShared() extends CallEnd;

/// The user stopped sharing the screen in the system's own menu.
final class const ScreenSharingStopped() extends CallEnd;

/// Pilot's display is gone or has another size.
final class const DisplayChanged() extends CallEnd;

sealed class const CallFailure() extends CallEnd implements Exception;

final class const NotSignedIn() extends CallFailure;

final class const UsedUp({required final DateTime resetsAt})
    extends CallFailure
    with ValueEquality {
  @override
  List<Object?> get fields => [resetsAt];
}

final class const CallRefused({final String? providerMessage})
    extends CallFailure
    with ValueEquality {
  @override
  List<Object?> get fields => [providerMessage];
}

final class const CallUnavailable() extends CallFailure;
