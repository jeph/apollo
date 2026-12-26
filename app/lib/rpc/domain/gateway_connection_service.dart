import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class const GatewayConnectionService({
  required final GatewayConnector _connector,
  required final ApolloRpcClientFactory _rpcClientFactory,
  required final AppLogger _log,
}) {
  Future<ApolloRpcClient> connectAndNegotiate({
    required RelayConnectionTarget target,
    SyncPosition? syncFrom,
  }) async {
    final GatewayChannel channel;
    try {
      channel = await _connector.connect(target: target, syncFrom: syncFrom);
    } on Exception catch (error, stackTrace) {
      _log.warning(
        'Could not connect to Hermes',
        tag: gatewayLogTag,
        error: error,
        stackTrace: stackTrace,
      );
      if (error is NoiseSessionException) {
        throw GatewayUnavailableRpcException(error.message);
      }
      rethrow;
    }
    return _rpcClientFactory.create(channel, syncFrom: syncFrom);
  }
}
