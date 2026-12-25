import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/rpc/data/web_socket_binary_channel.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

Future<HttpServer> _startServer(
  Future<void> Function(HttpRequest request) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) => unawaited(handle(request)));
  addTearDown(() => server.close(force: true));
  return server;
}

Future<BinaryTransportChannel> _connect(HttpServer server) async {
  final channel = await const WebSocketChannelConnector().connect(
    Uri.parse('ws://127.0.0.1:${server.port}/v2/app/mbx?device_id=dev'),
    handshake: Uint8List.fromList([0xfb, 0xff, 0x01, 0x02]),
  );
  addTearDown(channel.close);
  return channel;
}

Future<Socket> _upgradeWithoutAnsweringPings(HttpRequest request) async =>
    (await _upgrade(request))..listen((_) {});

Future<Socket> _upgrade(HttpRequest request) async {
  final key = request.headers.value('sec-websocket-key')!;
  request.response
    ..statusCode = HttpStatus.switchingProtocols
    ..headers.set(HttpHeaders.connectionHeader, 'Upgrade')
    ..headers.set(HttpHeaders.upgradeHeader, 'websocket')
    ..headers.set('Sec-WebSocket-Accept', WebSocketChannel.signKey(key));
  return await request.response.detachSocket();
}

void main() {
  group('WebSocketChannelConnector', () {
    test('should send the handshake with the connection request', () async {
      final received = Completer<(String?, String)>();
      final server = await _startServer((request) async {
        received.complete((
          request.headers.value('authorization'),
          request.uri.toString(),
        ));
        await WebSocketTransformer.upgrade(request);
      });

      await _connect(server);

      expect(await received.future, (
        'Noise -_8BAg',
        '/v2/app/mbx?device_id=dev',
      ));
    });

    test('should send the relay password only when one is set', () async {
      final received = <String?>[];
      final server = await _startServer((request) async {
        received.add(request.headers.value('apollo-relay-password'));
        await WebSocketTransformer.upgrade(request);
      });

      for (final password in [null, 'pässword 🔑']) {
        final channel = await const WebSocketChannelConnector().connect(
          Uri.parse('ws://127.0.0.1:${server.port}/v2/app/mbx'),
          handshake: Uint8List(1),
          relayPassword: password,
        );
        addTearDown(channel.close);
      }

      expect(received, [null, 'cMOkc3N3b3JkIPCflJE']);
    });

    test('should explain that the relay refused the password', () async {
      final server = await _startServer((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
      });

      await expectLater(
        const WebSocketChannelConnector().connect(
          Uri.parse('ws://127.0.0.1:${server.port}/v2/app/mbx'),
          handshake: Uint8List(1),
          relayPassword: 'wrong',
        ),
        throwsA(
          isA<RpcTransportException>().having(
            (error) => error.message,
            'message',
            startsWith('The relay refused the password.'),
          ),
        ),
      );
    });

    test(
      'should fail promptly when the relay refuses the connection',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final unusedPort = server.port;
        await server.close();

        await expectLater(
          const WebSocketChannelConnector()
              .connect(
                Uri.parse('ws://127.0.0.1:$unusedPort/v2/app/mbx'),
                handshake: Uint8List(1),
              )
              .timeout(const Duration(seconds: 3)),
          throwsA(
            isA<RpcTransportException>()
                .having(
                  (error) => error.message,
                  'message',
                  'Could not reach the relay.',
                )
                .having(
                  (error) => error.logDetail,
                  'logDetail',
                  allOf(
                    contains('Connection refused'),
                    isNot(contains('127.0.0.1')),
                    isNot(contains('mbx')),
                  ),
                ),
          ),
        );
      },
    );

    test(
      'should log only the status of a relay behind a broken proxy',
      () async {
        final server = await _startServer((request) async {
          request.response.statusCode = HttpStatus.badGateway;
          await request.response.close();
        });

        await expectLater(
          _connect(server),
          throwsA(
            isA<RpcTransportException>().having(
              (error) => error.logDetail,
              'logDetail',
              'HTTP status 502',
            ),
          ),
        );
      },
    );

    test('should give up on a relay that never answers', () async {
      final server = await _startServer((_) => Completer<void>().future);

      await expectLater(
        const WebSocketChannelConnector(
          connectTimeout: Duration(milliseconds: 50),
        ).connect(
          Uri.parse('ws://127.0.0.1:${server.port}'),
          handshake: Uint8List(1),
        ),
        throwsA(isA<RpcTransportException>()),
      );
    });
  });

  group('WebSocketBinaryChannel', () {
    test(
      'should send and receive binary frames until either side closes',
      () async {
        final server = await _startServer((request) async {
          final socket = await WebSocketTransformer.upgrade(request);
          socket.add(await socket.first);
          await socket.close();
        });
        final channel = await _connect(server);

        await channel.sendBytes(Uint8List.fromList([1, 2, 3]));

        expect(await channel.receiveBytes(), [1, 2, 3]);
        expect(await channel.receiveBytes(), isNull);
      },
    );

    test('should reject unexpected text frames', () async {
      final server = await _startServer((request) async {
        (await WebSocketTransformer.upgrade(request)).add('unexpected');
      });
      final channel = await _connect(server);

      await expectLater(
        channel.receiveBytes(),
        throwsA(isA<RpcTransportException>()),
      );
    });

    test('should end when the other side silently disappears', () async {
      final server = await _startServer(_upgradeWithoutAnsweringPings);
      final channel = await _connect(server)
        ..checkConnectionEvery(const Duration(milliseconds: 50));

      expect(
        await channel.receiveBytes().timeout(const Duration(seconds: 5)),
        isNull,
      );
    });

    test('should stay open while a quiet connection answers pings', () async {
      late WebSocket relay;
      final server = await _startServer((request) async {
        relay = await WebSocketTransformer.upgrade(request)
          ..listen((_) {});
      });
      final channel = await _connect(server)
        ..checkConnectionEvery(const Duration(milliseconds: 200));

      final next = channel.receiveBytes();
      await Future<void>.delayed(const Duration(seconds: 1));
      relay.add([7]);

      expect(await next, [7]);
    });

    test(
      'should notice a dead connection soon after a network change',
      () async {
        final server = await _startServer(_upgradeWithoutAnsweringPings);
        final channel = await _connect(server)
          ..checkConnectionEvery(const Duration(minutes: 1))
          ..checkConnectionNow(const Duration(milliseconds: 50));

        expect(
          await channel.receiveBytes().timeout(const Duration(seconds: 5)),
          isNull,
        );
      },
    );

    test(
      'should not let requests or more changes postpone the check',
      () async {
        final server = await _startServer(_upgradeWithoutAnsweringPings);
        final channel = await _connect(server);
        final repeated = Timer.periodic(const Duration(milliseconds: 20), (_) {
          channel
            ..checkConnectionEvery(const Duration(minutes: 1))
            ..checkConnectionNow(const Duration(milliseconds: 100));
        });
        addTearDown(repeated.cancel);

        expect(
          await channel.receiveBytes().timeout(const Duration(seconds: 5)),
          isNull,
        );
      },
    );

    test('should keep a healthy connection after a network change and then '
        'check it as rarely as before', () async {
      final pings = <DateTime>[];
      final server = await _startServer((request) async {
        final socket = await _upgrade(request);
        socket.listen((frame) {
          if (frame.first != 0x89) return;
          pings.add(DateTime.now());
          socket.add([0x8a, 0]);
        });
      });
      final channel = await _connect(server)
        ..checkConnectionEvery(const Duration(minutes: 1));
      final closed = channel.receiveBytes();

      channel.checkConnectionNow(const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final during = pings.length;
      await Future<void>.delayed(const Duration(milliseconds: 600));

      expect(during, inInclusiveRange(1, 3));
      expect(pings, hasLength(during));
      expect(
        closed.timeout(const Duration(milliseconds: 50)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('should stay open after a network change while data arrives ahead of '
        'the pong', () async {
      final server = await _startServer((request) async {
        final socket = await _upgradeWithoutAnsweringPings(request);
        for (var i = 0; i < 20; i++) {
          socket.add([0x82, 1, i]);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      final channel = await _connect(server)
        ..checkConnectionNow(const Duration(milliseconds: 250));

      final received = [
        for (var i = 0; i < 20; i++) ...?await channel.receiveBytes(),
      ];

      expect(received, List.generate(20, (i) => i));
    });

    test('should stay open while data arrives ahead of the pong', () async {
      final server = await _startServer((request) async {
        final socket = await _upgradeWithoutAnsweringPings(request);
        for (var i = 0; i < 30; i++) {
          socket.add([0x82, 1, i]);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      final channel = await _connect(server)
        ..checkConnectionEvery(const Duration(milliseconds: 500));

      final received = [
        for (var i = 0; i < 30; i++) ...?await channel.receiveBytes(),
      ];

      expect(received, List.generate(30, (i) => i));
    });
  });
}
