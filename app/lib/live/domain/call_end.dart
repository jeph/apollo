import 'package:apollo/live/domain/live_microphone.dart';
import 'package:meta/meta.dart';

@immutable
sealed class CallEnd {
  const new();
}

final class HungUp extends CallEnd {
  const new();
}

final class WentQuiet extends CallEnd {
  const new();
}

final class ConnectionLost extends CallEnd {
  const new();
}

final class TimeLimitReached extends CallEnd {
  const new();
}

/// The call never started, because Android or another part of Apollo didn't let
/// it have the microphone.
final class MicrophoneRefused extends CallEnd {
  const new(this.reason);

  final LiveMicrophoneRefusal reason;

  @override
  bool operator ==(Object other) =>
      other is MicrophoneRefused && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}

/// Hermes, or its Apollo plugin, is too old for Live.
final class NotSupported extends CallEnd {
  const new();
}

sealed class CallFailure extends CallEnd implements Exception {
  const new();
}

final class NotSignedIn extends CallFailure {
  const new();
}

/// Can stop a call from starting, or end one. `resetsAt` is null when the
/// provider didn't say.
final class UsedUp extends CallFailure {
  const new({this.resetsAt});

  final DateTime? resetsAt;

  @override
  bool operator ==(Object other) =>
      other is UsedUp && resetsAt == other.resetsAt;

  @override
  int get hashCode => resetsAt.hashCode;
}

final class CallRefused extends CallFailure {
  const new({this.providerMessage});

  final String? providerMessage;

  @override
  bool operator ==(Object other) =>
      other is CallRefused && providerMessage == other.providerMessage;

  @override
  int get hashCode => providerMessage.hashCode;
}

final class CallUnavailable extends CallFailure {
  const new();
}
