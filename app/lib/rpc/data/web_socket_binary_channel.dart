import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

final class WebSocketBinaryChannel implements BinaryTransportChannel {
  new(WebSocket socket)
    : _socket = socket,
      _channel = IOWebSocketChannel(socket) {
    checkConnectionEvery(waitingConnectionCheckInterval);
  }

  final WebSocket _socket;
  final WebSocketChannel _channel;
  late final _iterator = StreamIterator<Object?>(_channel.stream);
  late Duration _checkInterval;
  Duration? _urgentInterval;
  Timer? _urgentCheckEnd;
  bool _closed = false;

  @override
  void checkConnectionEvery(Duration interval) {
    _checkInterval = interval;
    if (_urgentInterval == null) _restartCheck();
  }

  @override
  void checkConnectionNow(Duration patience) {
    if (_closed) return;
    // Restarting a running check would let frequent changes postpone it.
    if (_urgentInterval == null) {
      _urgentInterval = patience;
      _restartCheck();
    }
    _urgentCheckEnd?.cancel();
    _urgentCheckEnd = Timer(_urgentInterval! * 3, () {
      _urgentInterval = null;
      _restartCheck();
    });
  }

  void _restartCheck() =>
      _socket.pingInterval = _urgentInterval ?? _checkInterval;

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
    _restartCheck();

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
    _urgentCheckEnd?.cancel();
    await _iterator.cancel();
    await _channel.sink.close();
  }
}

final class WebSocketChannelConnector implements WebSocketTransportConnector {
  const new({this.connectTimeout = defaultRelayConnectTimeout});

  final Duration connectTimeout;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) async {
    final opening = WebSocket.connect(
      uri.toString(),
      headers: {
        HttpHeaders.authorizationHeader:
            'Noise ${encodeBase64UrlNoPad(handshake)}',
        if (relayPassword != null)
          relayPasswordHeader: encodeBase64UrlNoPad(utf8.encode(relayPassword)),
      },
    );
    try {
      return WebSocketBinaryChannel(await opening.timeout(connectTimeout));
    } on Object catch (error) {
      opening.then((late) => late.close()).ignore();
      if (error case WebSocketException(
        httpStatusCode: HttpStatus.unauthorized,
      )) {
        throw const RpcTransportException(
          'The relay refused the password. Check APOLLO_RELAY_PASSWORD on the '
          'Hermes machine and get a new pairing code.',
        );
      }
      throw RpcTransportException('failed to connect to relay $uri: $error');
    }
  }
}
