import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/data/zlib_message_compressor.dart';
import 'package:apollo/noise/domain/message_compressor.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/noise_stream_channel.dart';
import 'package:apollo/rpc/data/web_socket_binary_channel.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:json_rpc_2/error_code.dart' as error_code;
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;
import 'package:stream_channel/stream_channel.dart';

GatewayConnector webSocketGatewayConnector() => NoiseGatewayConnector(
  connector: const WebSocketChannelConnector(),
  cipherFactory: CryptographyNoiseCipherFactory(),
  compressor: const ZlibMessageCompressor(),
);

final class NoiseGatewayConnector implements GatewayConnector {
  const new({
    required this._connector,
    required this._cipherFactory,
    required this._compressor,
    this._framingConfig,
  });

  final WebSocketTransportConnector _connector;
  final NoiseCipherFactory _cipherFactory;
  final MessageCompressor _compressor;
  final FramingConfig? _framingConfig;

  @override
  Future<GatewayChannel> connect({
    required RelayConnectionTarget target,
    required Uint8List psk,
    required Uint8List remoteStaticPublicKey,
    required int protocolVersion,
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
      initialPayload: encodeHello(protocolVersion: protocolVersion),
    );
    final transport = await _connector.connect(
      target.toWebSocketUri(),
      handshake: handshake.firstMessage,
      relayPassword: target.relayPassword,
    );
    try {
      final result = await handshake.complete(transport);
      return _NoiseGatewayChannel(
        result.channel,
        helloInfo: decodeHello(result.remotePayload),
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

final class _NoiseGatewayChannel implements GatewayChannel {
  new(this._channel, {required this.helloInfo})
    : _json = jsonDocument.bind(NoiseStringStreamChannel(_channel));

  final NoiseEncryptedChannel _channel;
  final StreamChannel<Object?> _json;

  @override
  final HelloInfo helloInfo;

  @override
  Uint8List get handshakeHash => _channel.handshakeHash;

  @override
  late final Stream<Object?> messages = _json.stream.handleError(
    (Object error) => _reportInvalidJson(error as FormatException),
    test: (error) => error is FormatException,
  );

  @override
  StreamSink<Object?> get sink => _json.sink;

  @override
  void checkConnectionEvery(Duration interval) =>
      _channel.checkConnectionEvery(interval);

  void _reportInvalidJson(FormatException error) => sink.add(
    json_rpc_2.RpcException(
      error_code.PARSE_ERROR,
      'Invalid JSON: ${error.message}',
    ).serialize(error.source),
  );
}
