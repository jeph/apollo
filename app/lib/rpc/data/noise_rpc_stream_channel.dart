import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/data/rpc_message_codec.dart';
import 'package:stream_channel/stream_channel.dart';

final class NoiseRpcStreamChannel extends StreamChannelMixin<Object?> {
  new(this._noiseChannel) {
    _outboundSubscription = _outboundController.stream.listen(
      _enqueueSend,
      onDone: _closeFromOutbound,
      cancelOnError: false,
    );
    unawaited(_pumpInbound());
  }

  final NoiseEncryptedChannel _noiseChannel;
  final StreamController<Object?> _inboundController =
      StreamController<Object?>();
  final StreamController<Object?> _outboundController =
      StreamController<Object?>();
  late final StreamSubscription<Object?> _outboundSubscription;
  Future<void> _sendChain = Future<void>.syncValue(null);
  bool _closed = false;
  bool _endedRemotely = false;

  bool get endedRemotely => _endedRemotely;

  @override
  Stream<Object?> get stream => _inboundController.stream;

  @override
  StreamSink<Object?> get sink => _outboundController.sink;

  void _enqueueSend(Object? message) {
    _sendChain = _sendChain.then((_) async {
      if (_closed) {
        return;
      }
      await _noiseChannel.sendMessage(encodeRpcMessage(message));
    });
    unawaited(
      _sendChain.catchError((Object error, StackTrace stackTrace) {
        if (!_inboundController.isClosed) {
          _inboundController.addError(error, stackTrace);
        }
        unawaited(_closeTransport());
      }),
    );
  }

  Future<void> _pumpInbound() async {
    try {
      while (!_closed) {
        final rawMessage = await _noiseChannel.receiveMessage();
        if (rawMessage == null) {
          _endedRemotely = !_closed;
          break;
        }
        if (!_inboundController.isClosed) {
          _deliver(rawMessage);
        }
      }
    } on Object catch (error, stackTrace) {
      if (!_closed) {
        _inboundController.addError(error, stackTrace);
      }
    } finally {
      await _closeTransport();
    }
  }

  void _deliver(Uint8List rawMessage) {
    final Object? message;
    try {
      message = decodeRpcMessage(rawMessage);
    } on FormatException catch (error, stackTrace) {
      _inboundController.addError(error, stackTrace);
      return;
    }
    _inboundController.add(message);
  }

  void _closeFromOutbound() {
    unawaited(_drainAndClose());
  }

  Future<void> _drainAndClose() async {
    try {
      await _sendChain;
    } on Object {
      // Errors on pending sends are already forwarded to the inbound stream.
    }
    await _closeTransport();
  }

  Future<void> _closeTransport() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await _outboundSubscription.cancel();
    if (!_outboundController.isClosed) {
      await _outboundController.close();
    }
    await _noiseChannel.close();
    await _inboundController.close();
  }
}
