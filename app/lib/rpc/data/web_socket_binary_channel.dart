import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

typedef WebSocketChannelOpener = WebSocketChannel Function(
  Uri uri, {
  Map<String, String> headers,
});

final class WebSocketBinaryChannel implements BinaryTransportChannel {
  new(this._channel) : _iterator = StreamIterator<Object?>(_channel.stream);

  final WebSocketChannel _channel;
  final StreamIterator<Object?> _iterator;
  bool _closed = false;

  @override
  int? get closeCode => _channel.closeCode;

  @override
  Future<Uint8List?> receiveBytes() async {
    if (_closed) {
      return null;
    }
    try {
      final hasNext = await _iterator.moveNext();
      if (!hasNext) {
        return null;
      }
    } on WebSocketChannelException catch (error) {
      throw RpcTransportException('WebSocket receive failed: $error');
    }

    final frame = _iterator.current;
    if (frame is Uint8List) {
      return frame;
    }
    if (frame is List<int>) {
      return Uint8List.fromList(frame);
    }
    throw const RpcTransportException('expected binary WebSocket frame');
  }

  @override
  Future<void> sendBytes(Uint8List payload) async {
    if (_closed) {
      throw const RpcTransportException('WebSocket channel is closed');
    }
    _channel.sink.add(payload);
  }

  @override
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await _iterator.cancel();
    await _channel.sink.close();
  }
}

final class WebSocketChannelConnector implements WebSocketTransportConnector {
  new({
    WebSocketChannelOpener? opener,
    this.connectTimeout = defaultRelayConnectTimeout,
  }) : _opener = opener ?? IOWebSocketChannel.connect;

  final WebSocketChannelOpener _opener;
  final Duration connectTimeout;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
  }) async {
    final channel = _opener(
      uri,
      headers: {
        HttpHeaders.authorizationHeader:
            'Noise ${encodeBase64UrlNoPad(handshake)}',
      },
    );
    try {
      await channel.ready.timeout(connectTimeout);
    } on Object catch (error) {
      // Do not await sink.close(): AdapterWebSocketChannel never attaches a
      // stream listener on connect failure, so awaiting sink.close() hangs.
      unawaited(_ignoreSinkCloseErrors(channel.sink.close()));
      throw RpcTransportException('failed to connect to relay $uri: $error');
    }
    return WebSocketBinaryChannel(channel);
  }
}

Future<void> _ignoreSinkCloseErrors(Future<void> future) async {
  try {
    await future;
  } on Object {
    return;
  }
}
