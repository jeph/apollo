import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/rpc/data/web_socket_binary_channel.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

final class _FakeWebSocketSink implements WebSocketSink {
  final List<Object?> sent = [];
  final Completer<void> _done = Completer<void>();
  bool closed = false;

  @override
  void add(dynamic data) {
    sent.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    if (!closed) {
      closed = true;
      _done.complete();
    }
  }

  @override
  Future<void> get done => _done.future;
}

final class _FakeWebSocketChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  new({Future<void>? ready}) : _ready = ready ?? Future<void>.syncValue(null);

  final StreamController<dynamic> controller = StreamController<dynamic>();
  final _FakeWebSocketSink fakeSink = _FakeWebSocketSink();
  final Future<void> _ready;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => _ready;

  @override
  WebSocketSink get sink => fakeSink;

  @override
  Stream<dynamic> get stream => controller.stream;
}

void main() {
  group('WebSocketBinaryChannel and WebSocketChannelConnector', () {
    test('should send and receive binary frames and close cleanly', () async {
      final fakeWs = _FakeWebSocketChannel();
      final connector = WebSocketChannelConnector(
        opener: (_, {headers = const {}}) => fakeWs,
      );
      final channel = await connector.connect(
        Uri.parse('ws://127.0.0.1:8080'),
        handshake: Uint8List(1),
      );

      final outbound = Uint8List.fromList([1, 2, 3]);
      await channel.sendBytes(outbound);
      expect(fakeWs.fakeSink.sent, equals([outbound]));

      fakeWs.controller.add(Uint8List.fromList([4, 5]));
      fakeWs.controller.add(<int>[6, 7]);
      unawaited(fakeWs.controller.close());

      expect(await channel.receiveBytes(), equals(Uint8List.fromList([4, 5])));
      expect(await channel.receiveBytes(), equals(Uint8List.fromList([6, 7])));
      expect(await channel.receiveBytes(), isNull);

      await channel.close();
      expect(fakeWs.fakeSink.closed, isTrue);
    });

    test('should send the handshake with the connection request', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final request = server.first.then((request) async {
        await WebSocketTransformer.upgrade(request);
        return request;
      });

      final channel = await WebSocketChannelConnector().connect(
        Uri.parse('ws://127.0.0.1:${server.port}/v2/app/mbx?device_id=dev'),
        handshake: Uint8List.fromList([0xfb, 0xff, 0x01, 0x02]),
      );

      final received = await request;
      expect(received.headers.value('authorization'), 'Noise -_8BAg');
      expect(received.uri.toString(), '/v2/app/mbx?device_id=dev');
      await channel.close();
      await server.close(force: true);
    });

    test('should reject unexpected text frames on binary channel', () async {
      final fakeWs = _FakeWebSocketChannel();
      final channel = WebSocketBinaryChannel(fakeWs);
      fakeWs.controller.add('unexpected-text');

      await expectLater(
        channel.receiveBytes(),
        throwsA(isA<RpcTransportException>()),
      );
      await channel.close();
    });

    test(
      'should wrap ready failure in RpcTransportException and close sink',
      () async {
        final fakeWs = _FakeWebSocketChannel(
          ready: Future<void>.error(WebSocketChannelException('refused')),
        );
        final connector = WebSocketChannelConnector(
          opener: (_, {headers = const {}}) => fakeWs,
        );

        await expectLater(
          connector.connect(
            Uri.parse('ws://127.0.0.1:8080'),
            handshake: Uint8List(1),
          ),
          throwsA(isA<RpcTransportException>()),
        );
        expect(fakeWs.fakeSink.closed, isTrue);
      },
    );

    test('should fail promptly without hanging when real relay socket refuses '
        'connection', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final unusedPort = server.port;
      await server.close();

      final connector = WebSocketChannelConnector(
        connectTimeout: const Duration(seconds: 2),
      );

      await expectLater(
        connector
            .connect(
              Uri.parse('ws://127.0.0.1:$unusedPort/v2/app/mbx'),
              handshake: Uint8List(1),
            )
            .timeout(const Duration(seconds: 3)),
        throwsA(isA<RpcTransportException>()),
      );
    });
  });
}
