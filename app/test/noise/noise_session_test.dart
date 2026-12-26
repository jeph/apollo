import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/data/noise_gateway_connector.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_transport.dart';

Future<NoiseSession> _makePendingResponderSession() async {
  final keyPair = await generateX25519KeyPair();
  final factory = CryptographyNoiseCipherFactory();
  return NoiseSession(
    compressor: rpcMessageCompressor(),
    cipher: await factory.create(
      NoiseResponderConfig(
        psk: Uint8List.fromList(List<int>.filled(32, 0x55)),
        localStaticPrivateKey: keyPair.privateKey,
      ),
    ),
  );
}

Future<({NoiseSession initiator, NoiseSession responder})>
_makeCompletedSessions({FramingConfig? framingConfig}) async {
  final keyPair = await generateX25519KeyPair();
  final psk = Uint8List.fromList(List<int>.filled(32, 0x42));
  final factory = CryptographyNoiseCipherFactory();

  final initiator = NoiseSession(
    compressor: rpcMessageCompressor(),
    cipher: await factory.create(
      NoiseInitiatorConfig(psk: psk, remoteStaticPublicKey: keyPair.publicKey),
    ),
    framingConfig: framingConfig,
  );
  final responder = NoiseSession(
    compressor: rpcMessageCompressor(),
    cipher: await factory.create(
      NoiseResponderConfig(psk: psk, localStaticPrivateKey: keyPair.privateKey),
    ),
    framingConfig: framingConfig,
  );

  final msg1 = await initiator.writeHandshakeMessage(Uint8List(0));
  await responder.readHandshakeMessage(msg1);
  final msg2 = await responder.writeHandshakeMessage(Uint8List(0));
  await initiator.readHandshakeMessage(msg2);
  return (initiator: initiator, responder: responder);
}

void main() {
  group('NoiseHandshakeConfig', () {
    Matcher refusesLengthOf(String key) => throwsA(
      isA<ArgumentError>()
          .having((error) => error.name, 'name', key)
          .having((error) => error.invalidValue, 'invalidValue', 31),
    );

    test('should refuse a PSK that is too short', () {
      expect(
        () => NoiseInitiatorConfig(
          psk: Uint8List(31),
          remoteStaticPublicKey: Uint8List(32),
        ),
        refusesLengthOf('psk'),
      );
      expect(
        () => NoiseResponderConfig(
          psk: Uint8List(31),
          localStaticPrivateKey: Uint8List(32),
        ),
        refusesLengthOf('psk'),
      );
    });

    test('should refuse a static key that is too short', () {
      expect(
        () => NoiseInitiatorConfig(
          psk: Uint8List(32),
          remoteStaticPublicKey: Uint8List(31),
        ),
        refusesLengthOf('remoteStaticPublicKey'),
      );
      expect(
        () => NoiseResponderConfig(
          psk: Uint8List(32),
          localStaticPrivateKey: Uint8List(31),
        ),
        refusesLengthOf('localStaticPrivateKey'),
      );
    });
  });

  group('NoiseSession refusals', () {
    Future<void> startHandshake(
      NoiseInitiatorConfig initiatorConfig,
      NoiseResponderConfig responderConfig,
    ) async {
      final factory = CryptographyNoiseCipherFactory();
      final initiator = await factory.create(initiatorConfig);
      final responder = await factory.create(responderConfig);
      await responder.readHandshakeMessage(
        await initiator.writeHandshakeMessage(Uint8List(0)),
      );
    }

    test('should refuse handshake with wrong PSK', () async {
      final keyPair = await generateX25519KeyPair();

      await expectLater(
        startHandshake(
          NoiseInitiatorConfig(
            psk: Uint8List.fromList(List<int>.filled(32, 0x11)),
            remoteStaticPublicKey: keyPair.publicKey,
          ),
          NoiseResponderConfig(
            psk: Uint8List.fromList(List<int>.filled(32, 0x22)),
            localStaticPrivateKey: keyPair.privateKey,
          ),
        ),
        throwsA(isA<NoiseHandshakeFailedException>()),
      );
    });

    test('should refuse handshake with wrong responder static key', () async {
      final realKeyPair = await generateX25519KeyPair();
      final wrongKeyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x33));

      await expectLater(
        startHandshake(
          NoiseInitiatorConfig(
            psk: psk,
            remoteStaticPublicKey: wrongKeyPair.publicKey,
          ),
          NoiseResponderConfig(
            psk: psk,
            localStaticPrivateKey: realKeyPair.privateKey,
          ),
        ),
        throwsA(isA<NoiseHandshakeFailedException>()),
      );
    });

    test('should refuse handshake with mismatched prologue', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x44));

      await expectLater(
        startHandshake(
          NoiseInitiatorConfig(
            psk: psk,
            remoteStaticPublicKey: keyPair.publicKey,
            prologue: Uint8List.fromList(utf8.encode('prologue-a')),
          ),
          NoiseResponderConfig(
            psk: psk,
            localStaticPrivateKey: keyPair.privateKey,
            prologue: Uint8List.fromList(utf8.encode('prologue-b')),
          ),
        ),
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

        expect(
          await sessions.responder.decryptFrame(first),
          equals(Uint8List.fromList(utf8.encode('first'))),
        );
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
        final keyPair = await generateX25519KeyPair();
        final psk = Uint8List.fromList(List<int>.filled(32, 0x77));
        final factory = CryptographyNoiseCipherFactory();
        final (initTransport, respTransport) = makeChannelPair();

        final initCipher = await factory.create(
          NoiseInitiatorConfig(
            psk: psk,
            remoteStaticPublicKey: keyPair.publicKey,
          ),
        );
        final respCipher = await factory.create(
          NoiseResponderConfig(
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
          framingConfig: const FramingConfig(
            maxChunkPayloadBytes: 8,
            maxMessageBytes: 64,
          ),
        );
        final (initTransport, respTransport) = makeChannelPair();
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
