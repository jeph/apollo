import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:stream_channel/stream_channel.dart';

Future<Uint8List> _encodeLargeMessage(String message) =>
    Isolate.run(() => utf8.encode(message));

final class NoiseStringStreamChannel extends StreamChannelMixin<String> {
  new(this._noiseChannel) {
    _outboundSubscription = _outboundController.stream.listen(
      _enqueueSend,
      onDone: _closeFromOutbound,
      cancelOnError: false,
    );
    unawaited(_pumpInbound());
  }

  final NoiseEncryptedChannel _noiseChannel;
  final StreamController<String> _inboundController =
      StreamController<String>();
  final StreamController<String> _outboundController =
      StreamController<String>();
  late final StreamSubscription<String> _outboundSubscription;
  Future<void> _sendChain = Future<void>.syncValue(null);
  bool _closed = false;

  @override
  Stream<String> get stream => _inboundController.stream;

  @override
  StreamSink<String> get sink => _outboundController.sink;

  void _enqueueSend(String message) {
    _sendChain = _sendChain.then((_) async {
      if (_closed) {
        return;
      }
      final encoded = message.length > noiseMaxChunkPayloadBytes
          ? await _encodeLargeMessage(message)
          : utf8.encode(message);
      await _noiseChannel.sendMessage(encoded);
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
          break;
        }
        final decoded = utf8.decode(rawMessage);
        if (!_inboundController.isClosed) {
          _inboundController.add(decoded);
        }
      }
    } on Object catch (error, stackTrace) {
      if (!_closed && !_inboundController.isClosed) {
        _inboundController.addError(error, stackTrace);
      }
    } finally {
      await _closeTransport();
    }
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
    if (!_inboundController.isClosed) {
      await _inboundController.close();
    }
  }
}
