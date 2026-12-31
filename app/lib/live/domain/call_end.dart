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

/// The call never started, because Android or another part of Apollo didn't let
/// it have the microphone.
final class const MicrophoneRefused(final LiveMicrophoneRefusal reason)
    extends CallEnd
    with ValueEquality {
  @override
  List<Object?> get fields => [reason];
}

/// Pilot can't use the device while Apollo's accessibility service is off.
final class const MobileControlOff() extends CallEnd;

/// The user didn't let Pilot see the screen.
final class const ScreenNotShared() extends CallEnd;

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
