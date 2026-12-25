import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class GatewayConnectionService {
  const new({
    required this._connector,
    required this._rpcClientFactory,
    required this._log,
  });

  final GatewayConnector _connector;
  final ApolloRpcClientFactory _rpcClientFactory;
  final AppLogger _log;

  Future<ApolloRpcClient> connectAndNegotiate({
    required RelayConnectionTarget target,
    required Uint8List psk,
    required Uint8List remoteStaticPublicKey,
    SyncPosition? syncFrom,
  }) async {
    final GatewayChannel channel;
    try {
      channel = await _connector.connect(
        target: target,
        psk: psk,
        remoteStaticPublicKey: remoteStaticPublicKey,
        syncFrom: syncFrom,
      );
    } on Exception catch (error, stackTrace) {
      _log.warning(
        'Could not connect to Hermes',
        tag: gatewayLogTag,
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
    return _rpcClientFactory.create(channel, syncFrom: syncFrom);
  }
}
