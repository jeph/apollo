import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/chat/data/rpc_chat_gateway_client.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/noise_gateway_connector.dart';
import 'package:apollo/rpc/data/noise_rpc_stream_channel.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;

import 'memory_transport.dart';
import 'recording_log_sink.dart';

const Map<String, Object> emptySyncMetadata = {
  'conversation_cursor': 'epoch:1',
  'inbox_revision': 0,
  'reset_conversations': true,
  'deleted_conversation_ids': <String>[],
  'closed_prompt_ids': <String>[],
};

GatewayConnectionService connectionServiceOver(
  WebSocketTransportConnector connector,
) => GatewayConnectionService(
  connector: NoiseGatewayConnector(
    connector: connector,
    cipherFactory: CryptographyNoiseCipherFactory(),
    compressor: rpcMessageCompressor(),
  ),
  rpcClientFactory: const JsonRpcClientFactory(log: quietLogger),
  log: quietLogger,
);

final class FakeConnector implements WebSocketTransportConnector {
  const new(this._connect);

  final Future<BinaryTransportChannel> Function(Uri uri) _connect;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) => _connect(uri);
}

final class ServerConnector implements WebSocketTransportConnector {
  const new(this._serve);

  final void Function(BinaryTransportChannel server) _serve;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) async {
    final (client, server) = makeChannelPair();
    _serve(server);
    await client.sendBytes(handshake);
    return client;
  }
}

Future<({json_rpc_2.Peer peer, Future<void> done})> startFakeNoiseRpcServer({
  required BinaryTransportChannel transport,
  required Uint8List responderPrivateKey,
  required Uint8List psk,
  required void Function(json_rpc_2.Peer peer) registerHandlers,
}) async {
  final factory = CryptographyNoiseCipherFactory();
  final responderCipher = await factory.create(
    NoiseResponderConfig(psk: psk, localStaticPrivateKey: responderPrivateKey),
  );
  final channel = await performResponderHandshake(
    transport: transport,
    cipher: responderCipher,
    compressor: rpcMessageCompressor(),
  );
  final peer = json_rpc_2.Peer.withoutJson(NoiseRpcStreamChannel(channel));
  registerHandlers(peer);
  final done = peer.listen();
  return (peer: peer, done: done);
}

void serveEmptySync(json_rpc_2.Peer peer) => peer
  ..registerMethod(
    'sync',
    (json_rpc_2.Parameters _) => {
      'conversations': <Object>[],
      'prompts': <Object>[],
      ...emptySyncMetadata,
      'inbox': <Object>[],
    },
  )
  ..registerMethod(
    'commands',
    (json_rpc_2.Parameters _) => {'commands': <Object>[]},
  );

Map<String, Object> helloReply(json_rpc_2.Parameters _) => const {};

void _declineHelloSync(json_rpc_2.Peer peer) =>
    peer.sendNotification('synced', {'result': null});

Future<
  ({
    RpcChatGatewayClient client,
    ChatGatewayTarget target,
    json_rpc_2.Peer peer,
    Future<void> Function() reconnect,
  })
>
connectChat(
  void Function(json_rpc_2.Peer peer) registerHandlers, {
  SyncPosition? syncFrom,
  void Function(json_rpc_2.Peer peer) answerHelloSync = _declineHelloSync,
}) async {
  final keyPair = await generateX25519KeyPair();
  final psk = Uint8List(32);
  final servers = <Future<({json_rpc_2.Peer peer, Future<void> done})>>[];
  void serve(BinaryTransportChannel transport) => servers.add(
    startFakeNoiseRpcServer(
      transport: transport,
      responderPrivateKey: keyPair.privateKey,
      psk: psk,
      registerHandlers: (peer) {
        peer.registerMethod('hello', (json_rpc_2.Parameters params) {
          if (params.asMap.containsKey('sync_from')) {
            Timer.run(() => answerHelloSync(peer));
          }
          return helloReply(params);
        });
        registerHandlers(peer);
      },
    ),
  );
  final client = RpcChatGatewayClient(
    connectionService: connectionServiceOver(ServerConnector(serve)),
  );
  final target = ChatGatewayTarget(
    relayUri: Uri.parse('ws://127.0.0.1:8080'),
    mailboxId: 'mbx-inbox',
    deviceId: 'dev-1',
    deviceSecret: psk,
    pluginPublicKey: keyPair.publicKey,
  );
  Future<void> connect() => client.connect(target, syncFrom: syncFrom);
  await connect();
  final server = await servers.first;
  addTearDown(() async {
    await client.disconnect();
    for (final started in servers) {
      await (await started).done;
    }
  });
  return (
    client: client,
    target: target,
    peer: server.peer,
    reconnect: connect,
  );
}
