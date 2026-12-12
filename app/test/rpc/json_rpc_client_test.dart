import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/noise_stream_channel.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;

import '../support/memory_transport.dart';

final class _FakeConnector implements WebSocketTransportConnector {
  new(this._channel);

  final BinaryTransportChannel _channel;
  Uri? connectedUri;

  @override
  Future<BinaryTransportChannel> connect(Uri uri) async {
    connectedUri = uri;
    return _channel;
  }
}

Future<({json_rpc_2.Peer peer, Future<void> done})> _startFakeNoiseRpcServer({
  required BinaryTransportChannel transport,
  required Uint8List responderPrivateKey,
  required Uint8List psk,
  required void Function(json_rpc_2.Peer peer) registerHandlers,
}) async {
  final factory = CryptographyNoiseCipherFactory();
  final responderCipher = await factory.create(
    NoiseHandshakeConfig(
      role: NoiseRole.responder,
      psk: psk,
      localStaticPrivateKey: responderPrivateKey,
    ),
  );
  final handshake = await performResponderHandshake(
    transport: transport,
    cipher: responderCipher,
  );
  final peer = json_rpc_2.Peer(NoiseStringStreamChannel(handshake.channel));
  registerHandlers(peer);
  final done = peer.listen();
  return (peer: peer, done: done);
}

void main() {
  group('GatewayConnectionService and JsonRpcClientAdapter', () {
    test(
      'should negotiate hello and exchange pair and server events over Noise',
      () async {
        final keyPair = await generateX25519KeyPair();
        final psk = Uint8List.fromList(List<int>.filled(32, 0x42));
        final (clientTransport, serverTransport) = makeChannelPair();
        final connector = _FakeConnector(clientTransport);

        final serverFuture = _startFakeNoiseRpcServer(
          transport: serverTransport,
          responderPrivateKey: keyPair.privateKey,
          psk: psk,
          registerHandlers: (peer) {
            peer
              ..registerMethod(rpcMethodHello, (json_rpc_2.Parameters params) {
                final version = params['protocol_version'].asInt;
                return {
                  'protocol_version': version,
                  'plugin_version': '0.1.0',
                  'min_protocol_version': 1,
                  'max_protocol_version': 1,
                };
              })
              ..registerMethod(rpcMethodPair, (json_rpc_2.Parameters params) {
                final name = params['device_name'].asString;
                expect(name, equals('Jeph’s iPhone 🚀'));
                return {
                  'device_id': 'dev-999',
                  'device_secret': 'sec-xyz',
                  'preview_key': 'prev-xyz',
                };
              });
          },
        );

        final service = GatewayConnectionService(
          connector: connector,
          cipherFactory: CryptographyNoiseCipherFactory(),
          rpcClientFactory: const JsonRpcClientFactory(),
        );

        final connected = await service.connectAndNegotiate(
          target: RelayConnectionTarget(
            relayUri: Uri.parse('https://relay.example.com'),
            mailboxId: 'mbx-abc',
            deviceId: 'dev-1',
          ),
          psk: psk,
          remoteStaticPublicKey: keyPair.publicKey,
        );
        final server = await serverFuture;

        expect(
          connector.connectedUri,
          equals(
            Uri.parse('wss://relay.example.com/v1/app/mbx-abc?device_id=dev-1'),
          ),
        );
        expect(
          connected.helloInfo,
          equals(
            const HelloInfo(
              protocolVersion: 1,
              pluginVersion: '0.1.0',
              minProtocolVersion: 1,
              maxProtocolVersion: 1,
            ),
          ),
        );

        final credentials = await connected.client.pair(
          deviceName: 'Jeph’s iPhone 🚀',
        );
        expect(
          credentials,
          equals(
            const PairCredentials(
              deviceId: 'dev-999',
              deviceSecret: 'sec-xyz',
              previewKey: 'prev-xyz',
            ),
          ),
        );

        final largeText = '🚀 Apollo chunked event — 日本語 & café\n' * 3000;
        expect(
          utf8.encode(largeText).length,
          greaterThan(noiseMaxMessageBytes),
        );
        final eventFuture = connected.client.events.first;
        server.peer.sendNotification('future_unknown_event', {
          'text': largeText,
        });
        final receivedEvent = await eventFuture;
        expect(receivedEvent.method, equals('future_unknown_event'));
        expect(receivedEvent.params['text'], equals(largeText));

        await connected.close();
        await server.done;
      },
    );

    test('should throw UnsupportedProtocolVersionException and close transport '
        'when plugin rejects hello version', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x55));
      final (clientTransport, serverTransport) = makeChannelPair();

      final serverFuture = _startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer.registerMethod(rpcMethodHello, (json_rpc_2.Parameters _) {
            throw json_rpc_2.RpcException(
              -32001,
              'Unsupported protocol version',
              data: {
                'reason': 'unsupported_protocol_version',
                'details': 'protocol version 99 is not supported',
                'min_protocol_version': 1,
                'max_protocol_version': 2,
              },
            );
          });
        },
      );

      final service = GatewayConnectionService(
        connector: _FakeConnector(clientTransport),
        cipherFactory: CryptographyNoiseCipherFactory(),
        rpcClientFactory: const JsonRpcClientFactory(),
      );

      await expectLater(
        service.connectAndNegotiate(
          target: RelayConnectionTarget(
            relayUri: Uri.parse('ws://127.0.0.1:8080'),
            mailboxId: 'mbx-abc',
          ),
          psk: psk,
          remoteStaticPublicKey: keyPair.publicKey,
          protocolVersion: 99,
        ),
        throwsA(
          isA<UnsupportedProtocolVersionException>()
              .having((e) => e.minProtocolVersion, 'minProtocolVersion', 1)
              .having((e) => e.maxProtocolVersion, 'maxProtocolVersion', 2),
        ),
      );

      final server = await serverFuture;
      await server.done;
      expect(clientTransport.closed, isTrue);
    });
  });
}
