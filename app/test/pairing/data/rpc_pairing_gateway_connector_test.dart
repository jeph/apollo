import 'dart:typed_data';

import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/data/zlib_message_compressor.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/pairing/data/rpc_pairing_gateway_connector.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_transport.dart';
import '../../support/pairing_fakes.dart';

final class _FakeConnector implements WebSocketTransportConnector {
  const new(this._channel);

  final BinaryTransportChannel _channel;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) async => _channel;
}

Future<GatewaySessionCheck> _verify({int? closeCode, Uint8List? reply}) async {
  final (client, relay) = makeChannelPair();
  client.closeCode = closeCode;
  if (reply != null) await relay.sendBytes(reply);
  await relay.close();
  return await RpcPairingGatewayConnector(
    connectionService: GatewayConnectionService(
      connector: _FakeConnector(client),
      cipherFactory: CryptographyNoiseCipherFactory(),
      compressor: const ZlibMessageCompressor(),
      rpcClientFactory: const JsonRpcClientFactory(),
    ),
  ).verifyPairedGateway(buildTestPairedGateway());
}

void main() {
  group('RpcPairingGatewayConnector', () {
    test('should report a phone that Hermes refuses as revoked', () async {
      expect(
        await _verify(closeCode: relayCloseCodeAppRefused),
        isA<GatewayRevoked>(),
      );
    });

    for (final (problem, closeCode, reply) in [
      ('drops before the reply', null, null),
      ('is closed by a restarting relay', 1001, null),
      ('finds Hermes offline', relayCloseCodePluginOffline, null),
      ('returns a damaged reply', null, Uint8List(64)),
    ]) {
      test('should stay paired when the connection $problem', () async {
        expect(
          await _verify(closeCode: closeCode, reply: reply),
          isA<GatewayUnreachable>(),
        );
      });
    }
  });
}
