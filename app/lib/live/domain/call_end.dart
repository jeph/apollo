import 'package:apollo/live/domain/live_microphone.dart';
import 'package:meta/meta.dart';

@immutable
sealed class const CallEnd();

final class const HungUp() extends CallEnd;

final class const WentQuiet() extends CallEnd;

final class const ConnectionLost() extends CallEnd;

final class const TimeLimitReached() extends CallEnd;

/// The call never started, because Android or another part of Apollo didn't let
/// it have the microphone.
final class const MicrophoneRefused(final LiveMicrophoneRefusal reason)
    extends CallEnd {
  @override
  bool operator ==(Object other) =>
      other is MicrophoneRefused && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}

sealed class const CallFailure() extends CallEnd implements Exception;

final class const NotSignedIn() extends CallFailure;

final class const UsedUp({required final DateTime resetsAt})
    extends CallFailure {
  @override
  bool operator ==(Object other) =>
      other is UsedUp && resetsAt == other.resetsAt;

  @override
  int get hashCode => resetsAt.hashCode;
}

final class const CallRefused({final String? providerMessage})
    extends CallFailure {
  @override
  bool operator ==(Object other) =>
      other is CallRefused && providerMessage == other.providerMessage;

  @override
  int get hashCode => providerMessage.hashCode;
}

final class const CallUnavailable() extends CallFailure;
