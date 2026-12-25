import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/data/noise_gateway_connector.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

final class _AsyncQueue<T> {
  final Queue<T> _items = Queue<T>();
  final Queue<Completer<T>> _waiters = Queue<Completer<T>>();

  void add(T item) {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(item);
      return;
    }
    _items.addLast(item);
  }

  Future<T> take() {
    if (_items.isNotEmpty) {
      return Future<T>.syncValue(_items.removeFirst());
    }
    final completer = Completer<T>();
    _waiters.addLast(completer);
    return completer.future;
  }
}

final class _MemoryTransportChannel implements BinaryTransportChannel {
  new({required this._inbound, required this._outbound});

  @override
  int? get closeCode => null;

  final _AsyncQueue<Uint8List?> _inbound;
  final _AsyncQueue<Uint8List?> _outbound;
  final List<Uint8List> sentFrames = [];

  @override
  Future<Uint8List?> receiveBytes() => _inbound.take();

  @override
  Future<void> sendBytes(Uint8List payload) async {
    sentFrames.add(payload);
    _outbound.add(payload);
  }

  @override
  void checkConnectionEvery(Duration interval) {}

  @override
  void checkConnectionNow(Duration patience) {}

  @override
  Future<void> close() async {
    _outbound.add(null);
  }
}

(_MemoryTransportChannel, _MemoryTransportChannel) _makeChannelPair() {
  final aToB = _AsyncQueue<Uint8List?>();
  final bToA = _AsyncQueue<Uint8List?>();
  return (
    _MemoryTransportChannel(inbound: bToA, outbound: aToB),
    _MemoryTransportChannel(inbound: aToB, outbound: bToA),
  );
}

Future<({Uint8List privateKey, Uint8List publicKey})>
_generateX25519KeyPair() async {
  final keyPair = await X25519().newKeyPair();
  final privateKey = Uint8List.fromList(await keyPair.extractPrivateKeyBytes());
  final publicKey = Uint8List.fromList(
    (await keyPair.extractPublicKey()).bytes,
  );
  return (privateKey: privateKey, publicKey: publicKey);
}

Future<NoiseSession> _makePendingResponderSession() async {
  final keyPair = await _generateX25519KeyPair();
  final factory = CryptographyNoiseCipherFactory();
  return NoiseSession(
    compressor: rpcMessageCompressor(),
    cipher: await factory.create(
      NoiseHandshakeConfig(
        role: NoiseRole.responder,
        psk: Uint8List.fromList(List<int>.filled(32, 0x55)),
        localStaticPrivateKey: keyPair.privateKey,
      ),
    ),
  );
}

Future<({NoiseSession initiator, NoiseSession responder})>
_makeCompletedSessions({FramingConfig? framingConfig}) async {
  final keyPair = await _generateX25519KeyPair();
  final psk = Uint8List.fromList(List<int>.filled(32, 0x42));
  final factory = CryptographyNoiseCipherFactory();

  final initiator = NoiseSession(
    compressor: rpcMessageCompressor(),
    cipher: await factory.create(
      NoiseHandshakeConfig(
        role: NoiseRole.initiator,
        psk: psk,
        remoteStaticPublicKey: keyPair.publicKey,
      ),
    ),
    framingConfig: framingConfig,
  );
  final responder = NoiseSession(
    compressor: rpcMessageCompressor(),
    cipher: await factory.create(
      NoiseHandshakeConfig(
        role: NoiseRole.responder,
        psk: psk,
        localStaticPrivateKey: keyPair.privateKey,
      ),
    ),
    framingConfig: framingConfig,
  );

  final msg1 = await initiator.writeHandshakeMessage();
  await responder.readHandshakeMessage(msg1);
  final msg2 = await responder.writeHandshakeMessage();
  await initiator.readHandshakeMessage(msg2);
  return (initiator: initiator, responder: responder);
}

void main() {
  group('NoiseSession refusals', () {
    test('should refuse handshake with wrong PSK', () async {
      final keyPair = await _generateX25519KeyPair();
      final factory = CryptographyNoiseCipherFactory();
      final initiator = await factory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.initiator,
          psk: Uint8List.fromList(List<int>.filled(32, 0x11)),
          remoteStaticPublicKey: keyPair.publicKey,
        ),
      );
      final responder = await factory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.responder,
          psk: Uint8List.fromList(List<int>.filled(32, 0x22)),
          localStaticPrivateKey: keyPair.privateKey,
        ),
      );

      final msg1 = await initiator.writeHandshakeMessage();

      await expectLater(
        responder.readHandshakeMessage(msg1),
        throwsA(isA<NoiseHandshakeFailedException>()),
      );
    });

    test('should refuse handshake with wrong responder static key', () async {
      final realKeyPair = await _generateX25519KeyPair();
      final wrongKeyPair = await _generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x33));
      final factory = CryptographyNoiseCipherFactory();

      final initiator = await factory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.initiator,
          psk: psk,
          remoteStaticPublicKey: wrongKeyPair.publicKey,
        ),
      );
      final responder = await factory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.responder,
          psk: psk,
          localStaticPrivateKey: realKeyPair.privateKey,
        ),
      );

      final msg1 = await initiator.writeHandshakeMessage();

      await expectLater(
        responder.readHandshakeMessage(msg1),
        throwsA(isA<NoiseHandshakeFailedException>()),
      );
    });

    test('should refuse handshake with mismatched prologue', () async {
      final keyPair = await _generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x44));
      final factory = CryptographyNoiseCipherFactory();

      final initiator = await factory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.initiator,
          psk: psk,
          remoteStaticPublicKey: keyPair.publicKey,
          prologue: Uint8List.fromList(utf8.encode('prologue-a')),
        ),
      );
      final responder = await factory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.responder,
          psk: psk,
          localStaticPrivateKey: keyPair.privateKey,
          prologue: Uint8List.fromList(utf8.encode('prologue-b')),
        ),
      );

      final msg1 = await initiator.writeHandshakeMessage();

      await expectLater(
        responder.readHandshakeMessage(msg1),
        throwsA(isA<NoiseHandshakeFailedException>()),
      );
    });

    test('should refuse tampered transport ciphertext', () async {
      final sessions = await _makeCompletedSessions();
      final frames = await sessions.initiator.encryptMessage(
        Uint8List.fromList(utf8.encode('authentic payload')),
      );
      final tampered = Uint8List.fromList(frames.first);
      tampered[0] ^= 0x01;

      await expectLater(
        sessions.responder.decryptFrame(tampered),
        throwsA(isA<NoiseAuthenticationException>()),
      );
    });

    test('should refuse replayed transport frames', () async {
      final sessions = await _makeCompletedSessions();
      final first = (await sessions.initiator.encryptMessage(
        Uint8List.fromList(utf8.encode('first')),
      )).first;

      expect(
        await sessions.responder.decryptFrame(first),
        equals(Uint8List.fromList(utf8.encode('first'))),
      );
      await expectLater(
        sessions.responder.decryptFrame(first),
        throwsA(isA<NoiseAuthenticationException>()),
      );
    });

    test(
      'should preserve receiver nonce after a rejected transport frame',
      () async {
        final sessions = await _makeCompletedSessions();
        final first = (await sessions.initiator.encryptMessage(
          Uint8List.fromList(utf8.encode('first')),
        )).first;
        final second = (await sessions.initiator.encryptMessage(
          Uint8List.fromList(utf8.encode('second')),
        )).first;

        await sessions.responder.decryptFrame(first);
        await expectLater(
          sessions.responder.decryptFrame(first),
          throwsA(isA<NoiseAuthenticationException>()),
        );

        expect(
          await sessions.responder.decryptFrame(second),
          equals(Uint8List.fromList(utf8.encode('second'))),
        );
      },
    );

    test('should refuse encryption before handshake finishes', () async {
      final session = await _makePendingResponderSession();

      await expectLater(
        session.encryptMessage(Uint8List.fromList(utf8.encode('early'))),
        throwsA(isA<NoiseStateException>()),
      );
    });

    test('should refuse decryption before handshake finishes', () async {
      final session = await _makePendingResponderSession();

      await expectLater(
        session.decryptFrame(Uint8List(32)),
        throwsA(isA<NoiseStateException>()),
      );
    });

    test('should refuse handshakeHash before handshake finishes', () async {
      final session = await _makePendingResponderSession();

      expect(session.handshakeHash, throwsA(isA<NoiseStateException>()));
    });
  });

  group('NoiseEncryptedChannel', () {
    test(
      'should complete handshake and exchange large chunked Unicode payload',
      () async {
        final keyPair = await _generateX25519KeyPair();
        final psk = Uint8List.fromList(List<int>.filled(32, 0x77));
        final factory = CryptographyNoiseCipherFactory();
        final (initTransport, respTransport) = _makeChannelPair();

        final initCipher = await factory.create(
          NoiseHandshakeConfig(
            role: NoiseRole.initiator,
            psk: psk,
            remoteStaticPublicKey: keyPair.publicKey,
          ),
        );
        final respCipher = await factory.create(
          NoiseHandshakeConfig(
            role: NoiseRole.responder,
            psk: psk,
            localStaticPrivateKey: keyPair.privateKey,
          ),
        );

        final handshake = await InitiatorHandshake.start(
          cipher: initCipher,
          compressor: rpcMessageCompressor(),
          initialPayload: Uint8List.fromList(utf8.encode('client-hello')),
        );
        await initTransport.sendBytes(handshake.firstMessage);
        final (initResult, responder) = await (
          handshake.complete(initTransport),
          performResponderHandshake(
            transport: respTransport,
            cipher: respCipher,
            compressor: rpcMessageCompressor(),
          ).then((channel) async {
            final message = await channel.receiveMessage();
            expect(utf8.decode(message!), 'client-hello');
            await channel.sendMessage(utf8.encode('server-hello'));
            return channel;
          }),
        ).wait;

        expect(utf8.decode(initResult.remotePayload), equals('server-hello'));
        expect(
          initResult.channel.handshakeHash,
          equals(responder.handshakeHash),
        );

        final largePayload = Uint8List.fromList(
          utf8.encode('🚀 Apollo chat history — 日本語 & café\n' * 5000),
        );
        expect(largePayload.length, greaterThan(noiseMaxMessageBytes * 3));

        await initResult.channel.sendMessage(largePayload);
        final received = await responder.receiveMessage();
        expect(received, equals(largePayload));
        for (final frame in initTransport.sentFrames) {
          expect(frame.length, lessThanOrEqualTo(noiseMaxMessageBytes));
        }

        await responder.sendMessage(Uint8List(0));
        expect(await initResult.channel.receiveMessage(), equals(Uint8List(0)));

        await initResult.channel.close();
        expect(await responder.receiveMessage(), isNull);
      },
    );

    test(
      'should throw TruncatedMessageException when peer closes mid-chunk',
      () async {
        final sessions = await _makeCompletedSessions(
          framingConfig: FramingConfig(
            maxChunkPayloadBytes: 8,
            maxMessageBytes: 64,
          ),
        );
        final (initTransport, respTransport) = _makeChannelPair();
        final respChannel = NoiseEncryptedChannel(
          transport: respTransport,
          session: sessions.responder,
        );

        final frames = await sessions.initiator.encryptMessage(
          Uint8List.fromList(utf8.encode('0123456789abcdef')),
        );
        expect(frames, hasLength(2));

        await initTransport.sendBytes(frames.first);
        await initTransport.close();

        await expectLater(
          respChannel.receiveMessage(),
          throwsA(isA<TruncatedMessageException>()),
        );
      },
    );
  });
}
