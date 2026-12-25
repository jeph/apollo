import 'package:apollo/config/domain/app_logger.dart';

sealed class ApolloRpcException implements Exception {
  const new(this.message);

  final String message;

  String get errorType => switch (this) {
    UnsupportedProtocolVersionException() =>
      'UnsupportedProtocolVersionException',
    PairingUnavailableException() => 'PairingUnavailableException',
    UnauthorizedRpcException() => 'UnauthorizedRpcException',
    UnknownMethodRpcException() => 'UnknownMethodRpcException',
    GatewayUnavailableRpcException() => 'GatewayUnavailableRpcException',
    NotFoundRpcException() => 'NotFoundRpcException',
    ConflictRpcException() => 'ConflictRpcException',
    InvalidRpcParamsException() => 'InvalidRpcParamsException',
    LiveNotSignedInRpcException() => 'LiveNotSignedInRpcException',
    LiveUsedUpRpcException() => 'LiveUsedUpRpcException',
    LiveRefusedRpcException() => 'LiveRefusedRpcException',
    LiveUnavailableRpcException() => 'LiveUnavailableRpcException',
    LiveTooSlowRpcException() => 'LiveTooSlowRpcException',
    RpcTransportException() => 'RpcTransportException',
  };

  @override
  String toString() => '$errorType: $message';
}

final class UnsupportedProtocolVersionException extends ApolloRpcException {
  const new(super.message, {this.minProtocolVersion, this.maxProtocolVersion});

  final int? minProtocolVersion;
  final int? maxProtocolVersion;
}

final class PairingUnavailableException extends ApolloRpcException {
  const new(super.message);
}

final class UnauthorizedRpcException extends ApolloRpcException {
  const new(super.message);
}

final class GatewayUnavailableRpcException extends ApolloRpcException {
  const new(super.message);
}

/// The plugin is older than the app and doesn't know the request.
final class UnknownMethodRpcException extends GatewayUnavailableRpcException {
  const new(super.message);
}

final class NotFoundRpcException extends ApolloRpcException {
  const new(super.message);
}

final class ConflictRpcException extends ApolloRpcException {
  const new(super.message);
}

final class InvalidRpcParamsException extends ApolloRpcException {
  const new(super.message);
}

final class LiveNotSignedInRpcException extends ApolloRpcException {
  const new(super.message);
}

final class LiveUsedUpRpcException extends ApolloRpcException {
  const new(super.message, {this.resetsAt, this.providerMessage});

  final DateTime? resetsAt;
  final String? providerMessage;
}

final class LiveRefusedRpcException extends ApolloRpcException {
  const new(super.message, {this.providerMessage});

  final String? providerMessage;
}

final class LiveUnavailableRpcException extends ApolloRpcException {
  const new(super.message);
}

final class LiveTooSlowRpcException extends ApolloRpcException {
  const new(super.message);
}

final class RpcTransportException extends ApolloRpcException
    implements LoggableError {
  const new(super.message, {this.errorCode, this.logDetail});

  final int? errorCode;

  @override
  final String? logDetail;
}
