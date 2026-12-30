import 'dart:typed_data';

import 'package:apollo/pairing/data/rpc_pairing_gateway_connector.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_transport.dart';
import '../../support/noise_rpc_server.dart';
import '../../support/pairing_fakes.dart';

Future<GatewaySessionCheck> _verify({int? closeCode, Uint8List? reply}) async {
  final (client, relay) = makeChannelPair();
  client.closeCode = closeCode;
  if (reply != null) await relay.sendBytes(reply);
  await relay.close();
  return await RpcPairingGatewayConnector(
    connectionService: connectionServiceOver(
      FakeConnector((_) async => client),
    ),
  ).verifyPairedGateway(buildTestPairedGateway());
}

void main() {
  group('RpcPairingGatewayConnector', () {
    test('should report a device that Hermes refuses as revoked', () async {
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
