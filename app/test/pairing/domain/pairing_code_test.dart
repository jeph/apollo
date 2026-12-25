import 'dart:typed_data';

import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pairing_fakes.dart';

void main() {
  group('PairingCode', () {
    final sha256 = CryptographySha256Digest();

    test('should reject invalid UTF-8 in a pasted code', () async {
      await expectLater(
        PairingCode.parse(
          'apollo://pair?v=%FF',
          allowCleartextRelay: false,
          sha256: sha256,
        ),
        throwsA(isA<InvalidPairingCodeException>()),
      );
    });

    test(
      'should parse valid apollo://pair URI with wss relay and derive keys',
      () async {
        final publicKey = Uint8List.fromList(
          List<int>.generate(32, (i) => i + 1),
        );
        final psk = Uint8List.fromList(List<int>.generate(32, (i) => i + 100));
        final raw = await buildValidPairingCodeUri(
          relayUrl: 'wss://relay.example.com:8443/apollo/',
          publicKey: publicKey,
          pairingSecret: psk,
          challengeId: 'AAECAwQFBgcICQoLDA0ODw',
        );

        final parsed = await PairingCode.parse(
          '  $raw \n',
          allowCleartextRelay: false,
          sha256: sha256,
        );

        expect(
          parsed.relayUri,
          equals(Uri.parse('wss://relay.example.com:8443/apollo')),
        );
        expect(parsed.pluginPublicKey, equals(publicKey));
        expect(parsed.pairingSecret, equals(psk));
        expect(parsed.challengeId, equals('AAECAwQFBgcICQoLDA0ODw'));
      },
    );

    test('should read an optional relay password', () async {
      for (final password in [null, 'pässword &=+/#%🔑']) {
        final parsed = await PairingCode.parse(
          await buildValidPairingCodeUri(relayPassword: password),
          allowCleartextRelay: false,
          sha256: sha256,
        );

        expect(parsed.relayPassword, password);
      }
    });

    test('should reject an empty or repeated relay password', () async {
      final code = await buildValidPairingCodeUri();
      for (final suffix in [
        '&relay_password=',
        '&relay_password=a&relay_password=b',
      ]) {
        await expectLater(
          PairingCode.parse(
            '$code$suffix',
            allowCleartextRelay: false,
            sha256: sha256,
          ),
          throwsA(isA<InvalidPairingCodeException>()),
          reason: suffix,
        );
      }
    });

    test('should name the version when it is unsupported', () async {
      final current = Uri.parse(await buildValidPairingCodeUri());
      final unsupported = current
          .replace(
            queryParameters: {
              ...current.queryParameters,
              'v': '${pairingCodeVersion + 1}',
            },
          )
          .toString();

      await expectLater(
        PairingCode.parse(
          unsupported,
          allowCleartextRelay: false,
          sha256: sha256,
        ),
        throwsA(
          isA<InvalidPairingCodeException>().having(
            (error) => error.message,
            'message',
            'Unsupported pairing code version 2.',
          ),
        ),
      );
    });

    test('should reject a missing, padded, or wrong-size challenge', () async {
      final missing = Uri.parse(await buildValidPairingCodeUri());
      final codes = [
        missing
            .replace(
              queryParameters: {
                for (final entry in missing.queryParameters.entries)
                  if (entry.key != 'challenge') entry.key: entry.value,
              },
            )
            .toString(),
        await buildValidPairingCodeUri(challengeId: 'AAECAwQFBgcICQoLDA0ODw=='),
        await buildValidPairingCodeUri(challengeId: 'AAECAwQFBgcICQoLDA0O'),
        await buildValidPairingCodeUri(challengeId: 'not a challenge!'),
        await buildValidPairingCodeUri(challengeId: 'défi-AQIDBAUGBwgJCgsMDQ'),
      ];

      for (final code in codes) {
        await expectLater(
          PairingCode.parse(code, allowCleartextRelay: false, sha256: sha256),
          throwsA(isA<InvalidPairingCodeException>()),
          reason: code,
        );
      }
    });

    test('should reject cleartext ws:// relay when disallowed', () async {
      final raw = await buildValidPairingCodeUri(
        relayUrl: 'ws://127.0.0.1:8080',
      );

      await expectLater(
        PairingCode.parse(raw, allowCleartextRelay: false, sha256: sha256),
        throwsA(isA<InvalidPairingCodeException>()),
      );

      final allowed = await PairingCode.parse(
        raw,
        allowCleartextRelay: true,
        sha256: sha256,
      );
      expect(allowed.relayUri, equals(Uri.parse('ws://127.0.0.1:8080')));
    });

    test(
      'should reject pairing code whose mailbox does not match key',
      () async {
        final raw = await buildValidPairingCodeUri();
        final uri = Uri.parse(raw);
        final tampered = uri
            .replace(
              queryParameters: {
                ...uri.queryParameters,
                'mailbox': 'tampered-mailbox-value',
              },
            )
            .toString();

        await expectLater(
          PairingCode.parse(
            tampered,
            allowCleartextRelay: true,
            sha256: sha256,
          ),
          throwsA(isA<InvalidPairingCodeException>()),
        );
      },
    );

    test('should reject malformed, empty, or wrong-scheme inputs', () async {
      final valid = await buildValidPairingCodeUri();
      for (final invalid in [
        valid.replaceFirst('pair?', 'pair/extra?'),
        '$valid#fragment',
        valid.replaceFirst('v=1', 'v=one'),
        '',
        '   ',
        'https://example.com',
        'apollo://other?v=1',
        'apollo://pair?v=99&relay=wss://r&mailbox=m&pk=a&psk=b',
        'apollo://pair?v=1&relay=wss://relay.example.com',
      ]) {
        await expectLater(
          PairingCode.parse(invalid, allowCleartextRelay: true, sha256: sha256),
          throwsA(isA<InvalidPairingCodeException>()),
          reason: invalid,
        );
      }
    });

    test('should format 16-character gateway fingerprint in 4-char groups', () {
      expect(
        formatGatewayFingerprint('3F9AC21B77E04D18'),
        equals('3F9A C21B 77E0 4D18'),
      );
    });
  });
}
