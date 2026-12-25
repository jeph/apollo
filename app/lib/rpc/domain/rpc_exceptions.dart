import 'package:apollo/config/domain/app_logger.dart';

sealed class ApolloRpcException implements Exception {
  const new(this.message);

  final String message;

  String get errorType => switch (this) {
    UnsupportedProtocolVersionException() =>
      'UnsupportedProtocolVersionException',
    PairingUnavailableException() => 'PairingUnavailableException',
    UnauthorizedRpcException() => 'UnauthorizedRpcException',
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
  const new(super.message, {required this.protocolVersion});

  final int protocolVersion;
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
  const new(super.message, {required this.resetsAt});

  final DateTime resetsAt;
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
