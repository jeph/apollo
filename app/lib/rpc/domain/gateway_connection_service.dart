import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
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
  const new({
    required this._connector,
    required this._cipherFactory,
    required this._rpcClientFactory,
    this._framingConfig,
  });

  final WebSocketTransportConnector _connector;
  final NoiseCipherFactory _cipherFactory;
  final ApolloRpcClientFactory _rpcClientFactory;
  final FramingConfig? _framingConfig;

  Future<ConnectedGateway> connectAndNegotiate({
    required RelayConnectionTarget target,
    required Uint8List psk,
    required Uint8List remoteStaticPublicKey,
    int protocolVersion = apolloProtocolVersion,
  }) async {
    final transport = await _connector.connect(target.toWebSocketUri());
    final HandshakeResult handshake;
    try {
      final cipher = await _cipherFactory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.initiator,
          psk: psk,
          remoteStaticPublicKey: remoteStaticPublicKey,
        ),
      );
      handshake = await performInitiatorHandshake(
        transport: transport,
        cipher: cipher,
        framingConfig: _framingConfig,
      );
    } on Object {
      final closeCode = transport.closeCode;
      await transport.close();
      if (_isGatewayUnavailableCloseCode(closeCode)) {
        throw RpcTransportException(
          'Hermes gateway is currently unavailable (close code $closeCode)',
          errorCode: closeCode,
        );
      }
      rethrow;
    }

    final client = _rpcClientFactory.create(handshake.channel);
    try {
      final helloInfo = await client.hello(protocolVersion: protocolVersion);
      return ConnectedGateway(
        client: client,
        helloInfo: helloInfo,
        handshakeHash: handshake.channel.handshakeHash,
      );
    } catch (_) {
      await client.close();
      rethrow;
    }
  }

  static bool _isGatewayUnavailableCloseCode(int? closeCode) {
    return closeCode == relayCloseCodePluginOffline ||
        closeCode == relayCloseCodePluginConnectTimeout ||
        closeCode == relayCloseCodeTooManyPendingSessions;
  }
}
