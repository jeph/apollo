import 'dart:typed_data';

import 'package:apollo/pairing/domain/pairing_code.dart';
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
        );

        final parsed = await PairingCode.parse(
          '  $raw \n',
          allowCleartextRelay: false,
          sha256: sha256,
        );

        expect(parsed.version, equals(1));
        expect(
          parsed.relayUri,
          equals(Uri.parse('wss://relay.example.com:8443/apollo')),
        );
        expect(parsed.pluginPublicKey, equals(publicKey));
        expect(parsed.pairingSecret, equals(psk));
      },
    );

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
      for (final invalid in [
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
        );
      }
    });

    test('should format 16-character gateway fingerprint in 4-char groups', () {
      expect(
        formatGatewayFingerprint('3f9ac21b77e04d18'),
        equals('3F9A C21B 77E0 4D18'),
      );
    });
  });
}
