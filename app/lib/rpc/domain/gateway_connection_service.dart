import 'dart:typed_data';

import 'package:apollo/noise/domain/message_compressor.dart';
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
    required this._compressor,
    required this._rpcClientFactory,
    this._framingConfig,
  });

  final WebSocketTransportConnector _connector;
  final NoiseCipherFactory _cipherFactory;
  final MessageCompressor _compressor;
  final ApolloRpcClientFactory _rpcClientFactory;
  final FramingConfig? _framingConfig;

  Future<ConnectedGateway> connectAndNegotiate({
    required RelayConnectionTarget target,
    required Uint8List psk,
    required Uint8List remoteStaticPublicKey,
    int protocolVersion = apolloProtocolVersion,
  }) async {
    final handshake = await InitiatorHandshake.start(
      cipher: await _cipherFactory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.initiator,
          psk: psk,
          remoteStaticPublicKey: remoteStaticPublicKey,
        ),
      ),
      compressor: _compressor,
      framingConfig: _framingConfig,
      initialPayload: _rpcClientFactory.encodeHello(
        protocolVersion: protocolVersion,
      ),
    );
    final transport = await _connector.connect(
      target.toWebSocketUri(),
      handshake: handshake.firstMessage,
      relayPassword: target.relayPassword,
    );
    try {
      final result = await handshake.complete(transport);
      return ConnectedGateway(
        helloInfo: _rpcClientFactory.decodeHello(result.remotePayload),
        client: _rpcClientFactory.create(result.channel),
        handshakeHash: result.channel.handshakeHash,
      );
    } on Object {
      final closeCode = transport.closeCode;
      await transport.close();
      if (closeCode == relayCloseCodeAppRefused) {
        throw const UnauthorizedRpcException('Hermes refused this phone');
      }
      if (isHermesUnavailableRelayCloseCode(closeCode)) {
        throw RpcTransportException(
          'Hermes gateway is currently unavailable (close code $closeCode)',
          errorCode: closeCode,
        );
      }
      rethrow;
    }
  }
}
