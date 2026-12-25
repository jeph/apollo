import 'package:apollo/config/domain/app_logger.dart';

sealed class const ApolloRpcException(final String message)
    implements Exception {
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

final class const UnsupportedProtocolVersionException(
  super.message, {
  required final int protocolVersion,
}) extends ApolloRpcException;

final class const PairingUnavailableException(super.message)
    extends ApolloRpcException;

final class const UnauthorizedRpcException(super.message)
    extends ApolloRpcException;

final class const GatewayUnavailableRpcException(super.message)
    extends ApolloRpcException;

final class const NotFoundRpcException(super.message)
    extends ApolloRpcException;

final class const ConflictRpcException(super.message)
    extends ApolloRpcException;

final class const InvalidRpcParamsException(super.message)
    extends ApolloRpcException;

final class const LiveNotSignedInRpcException(super.message)
    extends ApolloRpcException;

final class const LiveUsedUpRpcException(
  super.message, {
  required final DateTime resetsAt,
}) extends ApolloRpcException;

final class const LiveRefusedRpcException(
  super.message, {
  final String? providerMessage,
}) extends ApolloRpcException;

final class const LiveUnavailableRpcException(super.message)
    extends ApolloRpcException;

final class const LiveTooSlowRpcException(super.message)
    extends ApolloRpcException;

final class const RpcTransportException(
  super.message, {
  final int? errorCode,
  @override final String? logDetail,
}) extends ApolloRpcException implements LoggableError;
