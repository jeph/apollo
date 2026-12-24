import 'dart:typed_data';

import 'package:apollo/chat/data/rpc_chat_gateway_client.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/data/zlib_message_compressor.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/notifications/data/rpc_push_revocation.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_transport.dart';
import '../../support/pairing_fakes.dart';

final class _FakeConnector implements WebSocketTransportConnector {
  const new(this._connect);

  final Future<BinaryTransportChannel> Function(Uri uri) _connect;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) => _connect(uri);
}

ChatGatewayTarget _buildGatewayTarget(Uint8List publicKey) {
  return ChatGatewayTarget(
    relayUri: Uri.parse('wss://relay.example.com'),
    mailboxId: 'mailbox-123',
    deviceId: 'device-1',
    deviceSecret: Uint8List.fromList(List<int>.filled(32, 7)),
    pluginPublicKey: publicKey,
  );
}

void main() {
  group('RpcPushRevocation', () {
    test('should omit the device URI from relay errors', () async {
      final gateway = buildTestPairedGateway();
      final revocation = RpcPushRevocation(
        connectionService: GatewayConnectionService(
          connector: _FakeConnector(
            (uri) async => throw RpcTransportException('Failed to reach $uri'),
          ),
          cipherFactory: CryptographyNoiseCipherFactory(),
          compressor: const ZlibMessageCompressor(),
          rpcClientFactory: const JsonRpcClientFactory(),
        ),
      );

      await expectLater(
        revocation.unregister(gateway),
        throwsA(
          isA<ChatGatewayUnavailableException>()
              .having(
                (error) => error.reason,
                'reason',
                ChatUnreachableReason.relay,
              )
              .having(
                (error) => error.message,
                'message',
                isNot(contains(gateway.deviceId)),
              ),
        ),
      );
    });
  });

  group('RpcChatGatewayClient reachability classification', () {
    test('should classify transport connect failures without relay close codes '
        'as relay unreachable', () async {
      final keys = await generateX25519KeyPair();
      final client = RpcChatGatewayClient(
        connectionService: GatewayConnectionService(
          connector: _FakeConnector(
            (uri) async => throw RpcTransportException(
              'failed to connect to relay $uri: Connection refused',
            ),
          ),
          cipherFactory: CryptographyNoiseCipherFactory(),
          compressor: const ZlibMessageCompressor(),
          rpcClientFactory: const JsonRpcClientFactory(),
        ),
      );

      await expectLater(
        client.connect(_buildGatewayTarget(keys.publicKey)),
        throwsA(
          isA<ChatGatewayUnavailableException>().having(
            (error) => error.reason,
            'reason',
            ChatUnreachableReason.relay,
          ),
        ),
      );
    });

    test('should tell a refused phone apart from an unreachable one', () async {
      final keys = await generateX25519KeyPair();
      final client = RpcChatGatewayClient(
        connectionService: GatewayConnectionService(
          connector: _FakeConnector((_) async {
            final (clientChannel, serverChannel) = makeChannelPair();
            clientChannel.closeCode = relayCloseCodeAppRefused;
            await serverChannel.close();
            return clientChannel;
          }),
          cipherFactory: CryptographyNoiseCipherFactory(),
          compressor: const ZlibMessageCompressor(),
          rpcClientFactory: const JsonRpcClientFactory(),
        ),
      );

      await expectLater(
        client.connect(_buildGatewayTarget(keys.publicKey)),
        throwsA(isA<ChatUnauthorizedException>()),
      );
    });

    test(
      'should classify relay plugin-offline close codes as Hermes unreachable',
      () async {
        final keys = await generateX25519KeyPair();
        for (final closeCode in const [
          relayCloseCodePluginOffline,
          relayCloseCodePluginConnectTimeout,
          relayCloseCodeTooManyPendingSessions,
        ]) {
          final client = RpcChatGatewayClient(
            connectionService: GatewayConnectionService(
              connector: _FakeConnector((_) async {
                final (clientChannel, serverChannel) = makeChannelPair();
                clientChannel.closeCode = closeCode;
                await serverChannel.close();
                return clientChannel;
              }),
              cipherFactory: CryptographyNoiseCipherFactory(),
              compressor: const ZlibMessageCompressor(),
              rpcClientFactory: const JsonRpcClientFactory(),
            ),
          );

          await expectLater(
            client.connect(_buildGatewayTarget(keys.publicKey)),
            throwsA(
              isA<ChatGatewayUnavailableException>().having(
                (error) => error.reason,
                'reason',
                ChatUnreachableReason.hermes,
              ),
            ),
          );
        }
      },
    );
  });
}
