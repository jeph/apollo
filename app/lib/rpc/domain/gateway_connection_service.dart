import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class ConnectedGateway {
  const new({
    required this.client,
    required this.helloInfo,
    required this.handshakeHash,
  });

  final ApolloRpcClient client;
  final HelloInfo helloInfo;
  final Uint8List handshakeHash;

  Future<void> close() => client.close();
}

final class GatewayConnectionService {
  const new({required this._connector, required this._rpcClientFactory});

  final GatewayConnector _connector;
  final ApolloRpcClientFactory _rpcClientFactory;

  Future<ConnectedGateway> connectAndNegotiate({
    required RelayConnectionTarget target,
    required Uint8List psk,
    required Uint8List remoteStaticPublicKey,
    int protocolVersion = apolloProtocolVersion,
    SyncPosition? syncFrom,
  }) async {
    final channel = await _connector.connect(
      target: target,
      psk: psk,
      remoteStaticPublicKey: remoteStaticPublicKey,
      protocolVersion: protocolVersion,
      syncFrom: syncFrom,
    );
    return ConnectedGateway(
      helloInfo: channel.helloInfo,
      client: _rpcClientFactory.create(channel, syncFrom: syncFrom),
      handshakeHash: channel.handshakeHash,
    );
  }
}
