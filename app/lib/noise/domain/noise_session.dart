import 'dart:typed_data';

import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/noise/domain/message_compressor.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_framing.dart';

final class NoiseSession {
  factory({
    required NoiseCipherState cipher,
    required MessageCompressor compressor,
    FramingConfig? framingConfig,
  }) {
    final resolvedConfig = framingConfig ?? defaultFramingConfig;
    return NoiseSession._(
      cipher: cipher,
      compressor: compressor,
      framingConfig: resolvedConfig,
      reassembler: FrameReassembler(
        compressor: compressor,
        config: resolvedConfig,
      ),
    );
  }

  new _({
    required this._cipher,
    required this._compressor,
    required this._framingConfig,
    required this._reassembler,
  });

  final NoiseCipherState _cipher;
  final MessageCompressor _compressor;
  final FramingConfig _framingConfig;
  final FrameReassembler _reassembler;

  bool get handshakeFinished => _cipher.handshakeFinished;

  bool get hasPendingChunks => _reassembler.hasPending;

  Uint8List handshakeHash() {
    _requireHandshakeFinished();
    return _cipher.handshakeHash();
  }

  Future<Uint8List> writeHandshakeMessage([Uint8List? payload]) {
    return _cipher.writeHandshakeMessage(payload);
  }

  Future<Uint8List> readHandshakeMessage(Uint8List message) {
    return _cipher.readHandshakeMessage(message);
  }

  Future<List<Uint8List>> encryptMessage(Uint8List payload) async {
    _requireHandshakeFinished();
    final chunks = encodeMessage(
      payload,
      compressor: _compressor,
      config: _framingConfig,
    );
    final encryptedFrames = <Uint8List>[];
    for (final chunk in chunks) {
      encryptedFrames.add(await _cipher.encrypt(chunk));
    }
    return encryptedFrames;
  }

  Future<Uint8List?> decryptFrame(Uint8List ciphertext) async {
    _requireHandshakeFinished();
    final plaintext = await _cipher.decrypt(ciphertext);
    return _reassembler.feed(plaintext);
  }

  void _requireHandshakeFinished() {
    if (!_cipher.handshakeFinished) {
      throw const NoiseStateException('Noise handshake is not finished');
    }
  }
}

final class NoiseEncryptedChannel {
  new({
    required this._transport,
    required this._session,
    this._handshakeMessage,
  });

  final BinaryTransportChannel _transport;
  final NoiseSession _session;
  Uint8List? _handshakeMessage;

  Uint8List get handshakeHash => _session.handshakeHash();

  Future<void> sendMessage(Uint8List payload) async {
    if (!_session.handshakeFinished) {
      await _transport.sendBytes(await _session.writeHandshakeMessage(payload));
      return;
    }
    final frames = await _session.encryptMessage(payload);
    for (final frame in frames) {
      await _transport.sendBytes(frame);
    }
  }

  Future<Uint8List?> receiveMessage() async {
    if (_handshakeMessage case final message?) {
      _handshakeMessage = null;
      return message;
    }
    while (true) {
      final ciphertext = await _transport.receiveBytes();
      if (ciphertext == null) {
        if (_session.hasPendingChunks) {
          throw const TruncatedMessageException(
            'transport closed mid-message before final chunk',
          );
        }
        return null;
      }
      final assembled = await _session.decryptFrame(ciphertext);
      if (assembled != null) {
        return assembled;
      }
    }
  }

  void checkConnectionEvery(Duration interval) =>
      _transport.checkConnectionEvery(interval);

  void checkConnectionNow(Duration patience) =>
      _transport.checkConnectionNow(patience);

  Future<void> close() => _transport.close();
}

final class HandshakeResult {
  const new({required this.channel, required this.remotePayload});

  final NoiseEncryptedChannel channel;
  final Uint8List remotePayload;
}

final class InitiatorHandshake {
  const new _({required this._session, required this.firstMessage});

  static Future<InitiatorHandshake> start({
    required NoiseCipherState cipher,
    required MessageCompressor compressor,
    FramingConfig? framingConfig,
    Uint8List? initialPayload,
  }) async {
    final session = NoiseSession(
      cipher: cipher,
      compressor: compressor,
      framingConfig: framingConfig,
    );
    return InitiatorHandshake._(
      session: session,
      firstMessage: await session.writeHandshakeMessage(initialPayload),
    );
  }

  final NoiseSession _session;
  final Uint8List firstMessage;

  Future<HandshakeResult> complete(BinaryTransportChannel transport) async {
    final replyMessage = await _receiveHandshakeFrame(
      transport,
      'peer closed before completing Noise handshake',
    );
    final remotePayload = await _session.readHandshakeMessage(replyMessage);
    return HandshakeResult(
      channel: NoiseEncryptedChannel(transport: transport, session: _session),
      remotePayload: remotePayload,
    );
  }
}

Future<NoiseEncryptedChannel> performResponderHandshake({
  required BinaryTransportChannel transport,
  required NoiseCipherState cipher,
  required MessageCompressor compressor,
  FramingConfig? framingConfig,
}) async {
  final session = NoiseSession(
    cipher: cipher,
    compressor: compressor,
    framingConfig: framingConfig,
  );
  final initialMessage = await _receiveHandshakeFrame(
    transport,
    'peer closed before sending Noise handshake message',
  );
  final message = await session.readHandshakeMessage(initialMessage);
  final channel = NoiseEncryptedChannel(
    transport: transport,
    session: session,
    handshakeMessage: message.isEmpty ? null : message,
  );
  if (message.isEmpty) await channel.sendMessage(Uint8List(0));
  return channel;
}

Future<Uint8List> _receiveHandshakeFrame(
  BinaryTransportChannel transport,
  String closedMessage,
) async {
  final frame = await transport.receiveBytes();
  if (frame == null) {
    throw NoiseHandshakeFailedException(closedMessage);
  }
  return frame;
}
