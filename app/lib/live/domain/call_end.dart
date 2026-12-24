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
