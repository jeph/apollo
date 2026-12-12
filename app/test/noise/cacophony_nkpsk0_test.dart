import 'dart:convert';
import 'dart:io';

import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

import 'hex_codec.dart';

void main() {
  group('CryptographyNoiseCipherFactory cacophony.txt vector', () {
    test('should match published Noise_NKpsk0_25519_ChaChaPoly_SHA256 vector '
        'byte for byte in both roles', () async {
      final vectorFile = File('../plugin/tests/noise/cacophony_nkpsk0.json');
      final rawJson =
          jsonDecode(vectorFile.readAsStringSync()) as Map<String, Object?>;

      final initPsks = (rawJson['init_psks']! as List<Object?>).cast<String>();
      final respPsks = (rawJson['resp_psks']! as List<Object?>).cast<String>();
      final messages = (rawJson['messages']! as List<Object?>)
          .cast<Map<String, Object?>>();

      final x25519 = X25519();
      final initEphemeralSeed = hexToBytes(
        rawJson['init_ephemeral']! as String,
      );
      final respEphemeralSeed = hexToBytes(
        rawJson['resp_ephemeral']! as String,
      );

      final initiatorFactory = CryptographyNoiseCipherFactory(
        generateEphemeralKeyPair: () =>
            x25519.newKeyPairFromSeed(initEphemeralSeed),
      );
      final responderFactory = CryptographyNoiseCipherFactory(
        generateEphemeralKeyPair: () =>
            x25519.newKeyPairFromSeed(respEphemeralSeed),
      );

      final initiator = await initiatorFactory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.initiator,
          psk: hexToBytes(initPsks.first),
          remoteStaticPublicKey: hexToBytes(
            rawJson['init_remote_static']! as String,
          ),
          prologue: hexToBytes(rawJson['init_prologue']! as String),
        ),
      );
      final responder = await responderFactory.create(
        NoiseHandshakeConfig(
          role: NoiseRole.responder,
          psk: hexToBytes(respPsks.first),
          localStaticPrivateKey: hexToBytes(rawJson['resp_static']! as String),
          prologue: hexToBytes(rawJson['resp_prologue']! as String),
        ),
      );

      final hs1Payload = hexToBytes(messages[0]['payload']! as String);
      final hs1Expected = hexToBytes(messages[0]['ciphertext']! as String);
      final hs1Wire = await initiator.writeHandshakeMessage(hs1Payload);
      expect(hs1Wire, equals(hs1Expected));
      expect(await responder.readHandshakeMessage(hs1Wire), equals(hs1Payload));

      final hs2Payload = hexToBytes(messages[1]['payload']! as String);
      final hs2Expected = hexToBytes(messages[1]['ciphertext']! as String);
      final hs2Wire = await responder.writeHandshakeMessage(hs2Payload);
      expect(hs2Wire, equals(hs2Expected));
      expect(await initiator.readHandshakeMessage(hs2Wire), equals(hs2Payload));

      final expectedHash = hexToBytes(rawJson['handshake_hash']! as String);
      expect(initiator.handshakeFinished, isTrue);
      expect(responder.handshakeFinished, isTrue);
      expect(initiator.handshakeHash(), equals(expectedHash));
      expect(responder.handshakeHash(), equals(expectedHash));

      final transportDirections = [
        (sender: initiator, receiver: responder),
        (sender: responder, receiver: initiator),
      ];
      for (var i = 2; i < messages.length; i++) {
        final payload = hexToBytes(messages[i]['payload']! as String);
        final expectedCiphertext = hexToBytes(
          messages[i]['ciphertext']! as String,
        );
        final direction = transportDirections[(i - 2) % 2];

        final ciphertext = await direction.sender.encrypt(payload);
        expect(ciphertext, equals(expectedCiphertext));
        expect(await direction.receiver.decrypt(ciphertext), equals(payload));
      }
    });
  });
}
