import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:apollo/chat/data/rpc_chat_gateway_client.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/noise/domain/message_compressor.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/notifications/data/approval_response.dart';
import 'package:apollo/notifications/domain/approval_action.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/rpc/data/isolate_gateway_connector.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/noise_gateway_connector.dart';
import 'package:apollo/rpc/data/noise_rpc_stream_channel.dart';
import 'package:apollo/rpc/data/web_socket_binary_channel.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;

import '../support/memory_transport.dart';
import '../support/recording_log_sink.dart';

const _patience = Duration(seconds: 10);
const _crashInterval = Duration(milliseconds: 1);
const _exitInterval = Duration(milliseconds: 2);
const Map<String, Object> _welcome = {
  'result': {
    'protocol_version': apolloProtocolVersion,
    'plugin_version': '0.1.0',
    'min_protocol_version': 1,
    'max_protocol_version': apolloProtocolVersion,
  },
};

const ApprovalAction _approval = (
  pairing: 'pairing',
  conversationId: 'trip',
  promptId: 'prompt-1',
  decision: ApprovalDecision.deny,
);

final class _PhoneTransport implements BinaryTransportChannel {
  new(HttpRequest request, this.socket)
    : _channel = WebSocketBinaryChannel(socket),
      _handshake = base64Url.decode(
        base64Url.normalize(
          request.headers.value('authorization')!.split(' ').last,
        ),
      );

  final WebSocket socket;
  final WebSocketBinaryChannel _channel;
  Uint8List? _handshake;
  int? framesUntilDrop;

  @override
  int? get closeCode => _channel.closeCode;

  @override
  Future<Uint8List?> receiveBytes() async {
    final handshake = _handshake;
    _handshake = null;
    return handshake ?? await _channel.receiveBytes();
  }

  @override
  Future<void> sendBytes(Uint8List payload) async {
    final framesLeft = framesUntilDrop;
    if (framesLeft == 0) return await _channel.close();
    if (framesLeft != null) framesUntilDrop = framesLeft - 1;
    await _channel.sendBytes(payload);
  }

  @override
  void checkConnectionEvery(Duration interval) =>
      _channel.checkConnectionEvery(interval);

  @override
  void checkConnectionNow(Duration patience) =>
      _channel.checkConnectionNow(patience);

  @override
  Future<void> close() => _channel.close();
}

final class _ObservedTransport implements BinaryTransportChannel {
  new(this._transport, this._checks);

  final BinaryTransportChannel _transport;
  final SendPort _checks;

  @override
  int? get closeCode => _transport.closeCode;

  @override
  Future<Uint8List?> receiveBytes() => _transport.receiveBytes();

  @override
  Future<void> sendBytes(Uint8List payload) => _transport.sendBytes(payload);

  @override
  void checkConnectionEvery(Duration interval) {
    if (interval == _crashInterval) {
      return Timer.run(() => throw StateError('private details'));
    }
    if (interval == _exitInterval) Isolate.exit();
    _checks.send(interval);
    _transport.checkConnectionEvery(interval);
  }

  @override
  void checkConnectionNow(Duration patience) {
    _checks.send(-patience);
    _transport.checkConnectionNow(patience);
  }

  @override
  Future<void> close() => _transport.close();
}

final class _ObservedConnector implements WebSocketTransportConnector {
  const new(this._checks);

  final SendPort _checks;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) async => _ObservedTransport(
    await const WebSocketChannelConnector().connect(
      uri,
      handshake: handshake,
      relayPassword: relayPassword,
    ),
    _checks,
  );
}

final class _ReportingCompressor implements MessageCompressor {
  const new(this._isolates);

  final SendPort _isolates;
  static final MessageCompressor _zlib = rpcMessageCompressor();

  @override
  Uint8List compress(Uint8List message) {
    _isolates.send(Isolate.current.controlPort);
    return _zlib.compress(message);
  }

  @override
  Uint8List decompress(Uint8List compressed, {required int maxBytes}) {
    _isolates.send(Isolate.current.controlPort);
    return _zlib.decompress(compressed, maxBytes: maxBytes);
  }
}

GatewayConnector Function() _observedConnector({
  required SendPort exits,
  required SendPort checks,
  required SendPort workers,
}) => () {
  Isolate.current.addOnExitListener(exits);
  return NoiseGatewayConnector(
    connector: _ObservedConnector(checks),
    cipherFactory: CryptographyNoiseCipherFactory(),
    compressor: _ReportingCompressor(workers),
  );
};

final class _Phone {
  new() {
    addTearDown(() {
      _exits.close();
      _checks.close();
      _workers.close();
    });
    _exits.listen((_) => exited++);
    _checks.listen((interval) => checks.add(interval as Duration));
    _workers.listen((port) => workers.add(port as SendPort));
  }

  final ReceivePort _exits = ReceivePort();
  final ReceivePort _checks = ReceivePort();
  final ReceivePort _workers = ReceivePort();
  int exited = 0;
  final List<Duration> checks = [];
  final Set<SendPort> workers = {};

  late final connector = IsolateGatewayConnector(
    _observedConnector(
      exits: _exits.sendPort,
      checks: _checks.sendPort,
      workers: _workers.sendPort,
    ),
  );
  final log = RecordingLogSink();
  late final service = GatewayConnectionService(
    connector: connector,
    rpcClientFactory: JsonRpcClientFactory(log: log.logger),
    log: log.logger,
  );
}

typedef _HermesSession = ({
  NoiseEncryptedChannel channel,
  _PhoneTransport transport,
});

final class _Hermes {
  new _(this._server, this._keys);

  static Future<_Hermes> start(
    Future<void> Function(_PhoneTransport transport) onPhone,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final hermes = _Hermes._(server, await generateX25519KeyPair());
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      hermes.connected++;
      unawaited(socket.done.whenComplete(() => hermes.disconnected++));
      await onPhone(_PhoneTransport(request, socket));
    });
    addTearDown(() => server.close(force: true));
    return hermes;
  }

  static Future<_Hermes> answering(
    Future<void> Function(_HermesSession session) onSession, {
    FramingConfig? framingConfig,
  }) async {
    late final _Hermes hermes;
    return hermes = await start((transport) async {
      final channel = await hermes.accept(transport, framingConfig);
      await onSession((channel: channel, transport: transport));
    });
  }

  static Future<_Hermes> serving(
    void Function(json_rpc_2.Peer peer) registerHandlers,
  ) => answering((session) async {
    final peer = json_rpc_2.Peer.withoutJson(
      NoiseRpcStreamChannel(session.channel),
    );
    registerHandlers(peer);
    await peer.listen();
  });

  final HttpServer _server;
  final ({Uint8List privateKey, Uint8List publicKey}) _keys;
  final Uint8List psk = Uint8List.fromList(List.filled(32, 7));
  int connected = 0;
  int disconnected = 0;

  Uri get relayUri => Uri.parse('ws://127.0.0.1:${_server.port}');

  Future<NoiseEncryptedChannel> accept(
    _PhoneTransport transport, [
    FramingConfig? framingConfig,
    Map<String, Object> helloReply = _welcome,
  ]) async {
    final channel = await performResponderHandshake(
      transport: transport,
      cipher: await CryptographyNoiseCipherFactory().create(
        NoiseHandshakeConfig(
          role: NoiseRole.responder,
          psk: psk,
          localStaticPrivateKey: _keys.privateKey,
        ),
      ),
      compressor: rpcMessageCompressor(),
      framingConfig: framingConfig,
    );
    final hello = await channel.receiveMessage();
    final {'id': Object? id} =
        jsonDecode(utf8.decode(hello!)) as Map<String, dynamic>;
    await channel.sendJson({'jsonrpc': '2.0', 'id': id, ...helloReply});
    return channel;
  }

  Future<GatewayChannel> connect(_Phone phone) => phone.connector.connect(
    target: RelayConnectionTarget.device(
      relayUri: relayUri,
      mailboxId: 'mbx',
      deviceId: 'dev',
    ),
    psk: psk,
    remoteStaticPublicKey: _keys.publicKey,
    protocolVersion: apolloProtocolVersion,
  );

  ChatGatewayTarget get chatTarget => ChatGatewayTarget(
    relayUri: relayUri,
    mailboxId: 'mbx',
    deviceId: 'dev',
    deviceSecret: psk,
    pluginPublicKey: _keys.publicKey,
  );

  PairedGateway get pairing => PairedGateway(
    relayUri: relayUri,
    mailboxId: 'mbx',
    pluginPublicKey: _keys.publicKey,
    deviceId: 'dev',
    deviceSecret: psk,
    previewKey: Uint8List(32),
    gatewayFingerprint: '3F9AC21B77E04D18',
    deviceName: 'Phone',
  );
}

extension on NoiseEncryptedChannel {
  Future<void> sendJson(Object? message) =>
      sendMessage(utf8.encode(jsonEncode(message)));

  Stream<Object?> get messages async* {
    for (
      var message = await receiveMessage();
      message != null;
      message = await receiveMessage()
    ) {
      yield jsonDecode(utf8.decode(message));
    }
  }
}

Future<void> _echo(_HermesSession session) async {
  await for (final message in session.channel.messages) {
    await session.channel.sendJson(message);
  }
}

Future<void> _until(bool Function() condition) async {
  final waited = Stopwatch()..start();
  while (!condition()) {
    if (waited.elapsed > _patience) fail('Timed out waiting.');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Future<void> _expectReleased(_Phone phone, _Hermes hermes) => _until(
  () =>
      phone.exited == hermes.connected &&
      hermes.disconnected == hermes.connected,
);

Uint8List _randomBytes(int length) {
  final random = Random(7);
  return Uint8List.fromList(
    List.generate(length, (_) => random.nextInt(256), growable: false),
  );
}

Future<void> _connectAndExit((PairedGateway, SendPort) start) async {
  final (gateway, connected) = start;
  await const GatewayConnectionService(
    connector: IsolateGatewayConnector(webSocketGatewayConnector),
    rpcClientFactory: JsonRpcClientFactory(log: quietLogger),
    log: quietLogger,
  ).connectAndNegotiate(
    target: gateway.toConnectionTarget(),
    psk: gateway.deviceSecret,
    remoteStaticPublicKey: gateway.pluginPublicKey,
  );
  Isolate.exit(connected);
}

void main() {
  group('IsolateGatewayConnector', () {
    late _Phone phone;

    setUp(() => phone = _Phone());

    test('should carry messages of every size and script in order', () async {
      final hermes = await _Hermes.answering(_echo);
      final channel = await hermes.connect(phone);
      final incompressible = base64Encode(
        _randomBytes(noiseMaxChunkPayloadBytes * 2),
      );
      final messages = [
        '',
        <String, Object?>{},
        <Object?>[],
        {'a': 1, 'b': -2.5, 'c': true, 'd': null},
        'café 日本語 🇵🇹 \u0000 "quoted" \\ \n',
        for (final length in [
          512,
          noiseMaxChunkPayloadBytes,
          noiseMaxChunkPayloadBytes + 1,
        ])
          for (final difference in [-3, -2, -1])
            incompressible.substring(0, length + difference),
        incompressible,
        '🚀' * 300000,
        for (var i = 0; i < 2000; i++) {'delta': i},
      ];

      await channel.sink.addStream(Stream.fromIterable(messages));

      expect(await channel.messages.take(messages.length).toList(), messages);
      await channel.sink.close();
      await _expectReleased(phone, hermes);
    });

    test('should compress and expand messages on another isolate', () async {
      final hermes = await _Hermes.answering(_echo);
      final channel = await hermes.connect(phone);
      final message = {'text': 'chat history ' * 100000};

      channel.sink.add(message);

      expect(await channel.messages.first, message);
      await channel.sink.close();
      await _expectReleased(phone, hermes);
      expect(phone.workers, hasLength(1));
      expect(phone.workers, isNot(contains(Isolate.current.controlPort)));
    });

    test('should accept the largest message and refuse a larger one', () async {
      String ofBytes(int length) => 'a' * (length - 2);
      final hermes = await _Hermes.answering(
        (session) async {
          await session.channel.sendJson(ofBytes(defaultMaxMessageBytes));
          await session.channel.sendJson(ofBytes(defaultMaxMessageBytes + 1));
        },
        framingConfig: FramingConfig(
          maxMessageBytes: defaultMaxMessageBytes + 1,
        ),
      );
      final channel = await hermes.connect(phone);
      final received = <int>[];
      final errors = <Object>[];
      final done = Completer<void>();
      channel.messages.listen(
        (message) => received.add((message! as String).length),
        onError: errors.add,
        onDone: done.complete,
      );

      await done.future;

      expect(received, [defaultMaxMessageBytes - 2]);
      expect(errors, [isA<MessageTooLargeException>()]);
      await _expectReleased(phone, hermes);
    });

    for (final (damage, error, send) in [
      (
        'a tampered frame',
        isA<NoiseAuthenticationException>(),
        (_HermesSession session) => session.transport.sendBytes(Uint8List(64)),
      ),
      (
        'a text frame',
        isA<RpcTransportException>(),
        (_HermesSession session) async => session.transport.socket.add('hi'),
      ),
    ]) {
      test('should end the connection after $damage', () async {
        final hermes = await _Hermes.answering((session) async {
          await session.channel.sendJson('intact');
          await send(session);
        });
        final channel = await hermes.connect(phone);

        await expectLater(
          channel.messages,
          emitsInOrder(['intact', emitsError(error), emitsDone]),
        );
        await _expectReleased(phone, hermes);
      });
    }

    test('should answer malformed JSON and stay connected', () async {
      final answer = Completer<Object?>();
      final hermes = await _Hermes.answering((session) async {
        await session.channel.sendMessage(utf8.encode('{"broken'));
        answer.complete(await session.channel.messages.first);
        await session.channel.sendJson('after');
      });
      final channel = await hermes.connect(phone);

      expect(await channel.messages.first, 'after');
      expect(await answer.future, {
        'jsonrpc': '2.0',
        'error': {
          'code': -32700,
          'message': 'Invalid JSON: Unterminated string',
          'data': {'request': '{"broken'},
        },
        'id': null,
      });
      await channel.sink.close();
      await _expectReleased(phone, hermes);
    });

    test('should fail when nothing listens at the relay address', () async {
      final unused = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = unused.port;
      await unused.close();

      await expectLater(
        phone.connector.connect(
          target: RelayConnectionTarget.device(
            relayUri: Uri.parse('ws://127.0.0.1:$port'),
            mailboxId: 'mbx',
            deviceId: 'dev',
          ),
          psk: Uint8List(32),
          remoteStaticPublicKey: (await generateX25519KeyPair()).publicKey,
          protocolVersion: apolloProtocolVersion,
        ),
        throwsA(isA<RpcTransportException>()),
      );
      await _until(() => phone.exited == 1);
    });

    for (final (closeCode, error) in [
      (relayCloseCodeAppRefused, isA<UnauthorizedRpcException>()),
      (
        relayCloseCodePluginOffline,
        isA<RpcTransportException>().having(
          (error) => error.errorCode,
          'errorCode',
          relayCloseCodePluginOffline,
        ),
      ),
      (1001, isA<NoiseHandshakeFailedException>()),
    ]) {
      test('should explain a connection closed with $closeCode', () async {
        final hermes = await _Hermes.start(
          (transport) => transport.socket.close(closeCode),
        );

        await expectLater(hermes.connect(phone), throwsA(error));
        await _expectReleased(phone, hermes);
      });
    }

    test('should name the versions of a Hermes that is too new', () async {
      late final _Hermes hermes;
      hermes = await _Hermes.start(
        (transport) => hermes.accept(transport, null, {
          'error': {
            'code': rpcErrorUnsupportedProtocolVersion,
            'message': 'Update Apollo',
            'data': {
              'reason': rpcReasonUnsupportedProtocolVersion,
              'details': 'Update Apollo',
              'min_protocol_version': 77,
              'max_protocol_version': 78,
            },
          },
        }),
      );

      await expectLater(
        hermes.connect(phone),
        throwsA(
          isA<UnsupportedProtocolVersionException>().having(
            (error) => (error.minProtocolVersion, error.maxProtocolVersion),
            'versions',
            (77, 78),
          ),
        ),
      );
      await _expectReleased(phone, hermes);
    });

    test('should refuse a handshake reply that it cannot decrypt', () async {
      final hermes = await _Hermes.start(
        (transport) => transport.sendBytes(Uint8List(64)),
      );

      await expectLater(
        hermes.connect(phone),
        throwsA(isA<NoiseHandshakeFailedException>()),
      );
      await _expectReleased(phone, hermes);
    });

    test('should pass on how often to check the connection', () async {
      final hermes = await _Hermes.answering(_echo);
      final channel = await hermes.connect(phone);
      const intervals = [Duration(seconds: 3), Duration(seconds: 4)];

      intervals.forEach(channel.checkConnectionEvery);
      channel
        ..checkConnectionNow(const Duration(seconds: 5))
        ..sink.add('sent');
      await channel.messages.first;

      expect(phone.checks, [...intervals, const Duration(seconds: -5)]);
      await channel.sink.close();
      await _expectReleased(phone, hermes);
    });

    test('should deliver what was sent before closing', () async {
      final received = <Object?>[];
      final hermes = await _Hermes.answering((session) async {
        await session.channel.messages.forEach(received.add);
      });
      final channel = await hermes.connect(phone);
      final chunk = base64Encode(_randomBytes(rpcAttachmentChunkBytes));

      for (var i = 0; i < 4; i++) {
        channel.sink.add('$i$chunk');
      }
      await channel.sink.close();

      await _expectReleased(phone, hermes);
      expect(received, [for (var i = 0; i < 4; i++) '$i$chunk']);
    });

    test('should close while a large message arrives', () async {
      final hermes = await _Hermes.answering((session) async {
        await session.channel.sendJson('first');
        await session.channel.sendJson(base64Encode(_randomBytes(4000000)));
        await session.channel.messages.drain<void>();
      });
      final channel = await hermes.connect(phone);

      expect(await channel.messages.first, 'first');
      await channel.sink.close();

      await _expectReleased(phone, hermes);
    });

    test('should release every connection after quick reconnects', () async {
      final hermes = await _Hermes.answering(_echo);

      for (var i = 0; i < 20; i++) {
        await (await hermes.connect(phone)).sink.close();
      }
      await Future.wait([
        for (var i = 0; i < 10; i++)
          hermes.connect(phone).then((channel) => channel.sink.close()),
      ]);

      await _expectReleased(phone, hermes);
      expect(hermes.connected, 30);
    });

    for (final (failure, interval) in [
      ('crashes', _crashInterval),
      ('disappears', _exitInterval),
    ]) {
      test('should lose the connection when its isolate $failure', () async {
        final hermes = await _Hermes.answering(_echo);
        final channel = await hermes.connect(phone);

        channel.checkConnectionEvery(interval);

        await expectLater(
          channel.messages,
          emitsInOrder([
            emitsError(
              isA<RpcTransportException>().having(
                (error) => error.message,
                'message',
                isNot(contains('private')),
              ),
            ),
            emitsDone,
          ]),
        );
        await _until(() => phone.exited == 1);
      });
    }

    test('should close the socket after a crash', () async {
      final hermes = await _Hermes.answering(_echo);
      final channel = await hermes.connect(phone);
      channel.messages.listen(null).onError((_) {});

      channel.checkConnectionEvery(_crashInterval);

      await _expectReleased(phone, hermes);
    });

    test('should close when the isolate that opened it ends', () async {
      final hermes = await _Hermes.answering(_echo);
      final connected = ReceivePort();

      await Isolate.spawn(_connectAndExit, (
        hermes.pairing,
        connected.sendPort,
      ));
      await connected.first;

      await _until(() => hermes.disconnected == 1);
    });
  });

  group('Chat over a connection isolate', () {
    late _Phone phone;
    late RpcChatGatewayClient client;

    setUp(() {
      phone = _Phone();
      client = RpcChatGatewayClient(connectionService: phone.service);
      addTearDown(client.disconnect);
    });

    test('should close a connection that was no longer wanted', () async {
      final reached = Completer<void>();
      final answer = Completer<void>();
      late final _Hermes hermes;
      hermes = await _Hermes.start((transport) async {
        reached.complete();
        await answer.future;
        await _echo((
          channel: await hermes.accept(transport),
          transport: transport,
        ));
      });
      final connecting = client.connect(hermes.chatTarget);
      await reached.future;

      await client.disconnect();
      answer.complete();
      await connecting;

      await _expectReleased(phone, hermes);
      expect(client.connectionState, ChatGatewayConnectionState.disconnected);
    });

    test('should reconnect after Hermes drops the connection', () async {
      late json_rpc_2.Peer peer;
      final hermes = await _Hermes.serving((connected) {
        peer = connected
          ..registerMethod(
            'commands',
            (json_rpc_2.Parameters _) => {'commands': <Object?>[]},
          );
      });
      await client.connect(hermes.chatTarget);

      await peer.close();
      await _until(
        () => client.connectionState == ChatGatewayConnectionState.disconnected,
      );

      expect(await client.fetchCommands(), isEmpty);
      expect(client.connectionState, ChatGatewayConnectionState.connected);
      expect(hermes.connected, 2);
    });

    test('should log a connection that drops in the middle of a message and '
        'reconnect', () async {
      var hasDropped = false;
      final hermes = await _Hermes.answering((session) async {
        if (hasDropped) return await _echo(session);
        hasDropped = true;
        session.transport.framesUntilDrop = 1;
        await session.channel.sendJson(
          base64Encode(_randomBytes(noiseMaxChunkPayloadBytes * 2)),
        );
      });
      await client.connect(hermes.chatTarget);
      await _until(
        () => client.connectionState == ChatGatewayConnectionState.disconnected,
      );

      await client.connect(hermes.chatTarget);
      expect(client.connectionState, ChatGatewayConnectionState.connected);
      await client.disconnect();
      await _expectReleased(phone, hermes);
      expect(phone.log.entries.single.error, isA<TruncatedMessageException>());
    });

    test('should log why an idle connection ended', () async {
      late _HermesSession hermesSide;
      final hermes = await _Hermes.answering((session) async {
        hermesSide = session;
      });
      await client.connect(hermes.chatTarget);

      await hermesSide.transport.close();
      await _until(() => phone.log.entries.isNotEmpty);

      expect(
        phone.log.entries.single.error,
        isA<RpcTransportException>().having(
          (error) => error.logDetail,
          'logDetail',
          startsWith('close code '),
        ),
      );
    });

    test('should still close without an error after Hermes hung up', () async {
      late _HermesSession hermesSide;
      final hermes = await _Hermes.answering((session) async {
        hermesSide = session;
      });
      final connected = await phone.service.connectAndNegotiate(
        target: hermes.pairing.toConnectionTarget(),
        psk: hermes.pairing.deviceSecret,
        remoteStaticPublicKey: hermes.pairing.pluginPublicKey,
      );

      await hermesSide.transport.close();
      await _until(() => phone.log.entries.isNotEmpty);

      await expectLater(connected.close(), completes);
    });
    test('should log a connection that could not be made', () async {
      final hermes = await _Hermes.start((_) async {});
      final target = hermes.chatTarget;
      await hermes._server.close(force: true);

      await expectLater(
        client.connect(target),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );

      expect(phone.log.entries.single.message, 'Could not connect to Hermes');
    });

    test('should log nothing when the app hangs up', () async {
      final hermes = await _Hermes.answering(_echo);
      await client.connect(hermes.chatTarget);

      await client.disconnect();
      await _expectReleased(phone, hermes);

      expect(phone.log.entries, isEmpty);
    });

    test('should upload and download a large file intact', () async {
      final bytes = _randomBytes(rpcAttachmentChunkBytes * 9 + 5);
      final stored = BytesBuilder();
      final hermes = await _Hermes.serving((peer) {
        peer
          ..registerMethod('upload_chunk', (json_rpc_2.Parameters params) {
            expect(params['offset'].asInt, stored.length);
            stored.add(params['data'].value as Uint8List);
            return {'next_offset': stored.length};
          })
          ..registerMethod(
            'send',
            (json_rpc_2.Parameters params) => {
              'conversation_id': 'trip',
              'client_message_id': 'photo',
              'deduplicated': false,
            },
          )
          ..registerMethod('get_attachment', (json_rpc_2.Parameters params) {
            final offset = params['offset'].asInt;
            final end = min(offset + rpcAttachmentChunkBytes, bytes.length);
            return {
              'data': Uint8List.sublistView(bytes, offset, end),
              'file_sha256': 'a' * 64,
            };
          });
      });
      await client.connect(hermes.chatTarget);

      await client.sendMessage(
        conversationId: 'trip',
        clientMessageId: 'photo',
        text: '',
        attachments: [
          OutgoingAttachment(
            name: 'photo.jpg',
            mimeType: 'image/jpeg',
            bytes: bytes,
          ),
        ],
      );
      final downloaded = BytesBuilder();
      await client.downloadAttachment(
        ChatAttachment(
          id: 'b' * 32,
          name: 'photo.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: bytes.length,
        ),
        offset: 0,
        write: (chunk) async => downloaded.add(chunk),
      );

      expect(stored.takeBytes(), bytes);
      expect(downloaded.takeBytes(), bytes);
    });
  });

  test('should answer an approval and close its connection', () async {
    final phone = _Phone();
    final answers = <Object?>[];
    final hermes = await _Hermes.serving((peer) {
      peer.registerMethod('respond', (json_rpc_2.Parameters params) {
        answers.add(params['choice'].value);
        return {
          'prompt_id': 'prompt-1',
          'conversation_id': 'trip',
          'accepted': true,
          'reason': 'answered',
        };
      });
    });

    final outcome = await RpcApprovalResponse(connectionService: phone.service)
        .respond(hermes.pairing, _approval);

    expect(outcome, ApprovalOutcome.answered);
    expect(answers, [_approval.decision.name]);
    await _expectReleased(phone, hermes);
  });
}
