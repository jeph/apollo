import 'package:apollo/pairing/data/secure_storage_credential_repository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pairing_fakes.dart';

void main() {
  group('SecureStorageCredentialRepository', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
    });

    test('should return null when no credentials are stored', () async {
      const repository = SecureStorageCredentialRepository(
        storage: FlutterSecureStorage(),
      );

      expect(await repository.load(), isNull);
    });

    test('should persist and reload paired gateway credentials', () async {
      const storage = FlutterSecureStorage();
      const repository = SecureStorageCredentialRepository(storage: storage);
      final expected = buildTestPairedGateway(
        relayUri: Uri.parse('wss://relay.example.com:8443'),
        deviceId: 'dev-secure-1',
        deviceName: "Jeph's iPhone",
        relayPassword: 'pässword 🔑',
      );

      await repository.save(expected);
      final loaded = await repository.load();

      expect(loaded, isNotNull);
      expect(loaded!.relayUri, equals(expected.relayUri));
      expect(loaded.mailboxId, equals(expected.mailboxId));
      expect(loaded.pluginPublicKey, equals(expected.pluginPublicKey));
      expect(loaded.deviceId, equals(expected.deviceId));
      expect(loaded.deviceSecret, equals(expected.deviceSecret));
      expect(loaded.previewKey, equals(expected.previewKey));
      expect(loaded.gatewayFingerprint, equals(expected.gatewayFingerprint));
      expect(loaded.deviceName, equals(expected.deviceName));
      expect(loaded.relayPassword, equals(expected.relayPassword));

      expect(await storage.read(key: secureStorageKeyPreviewKey), isNotNull);
    });

    test(
      'should forget the old password after pairing an open relay',
      () async {
        const repository = SecureStorageCredentialRepository(
          storage: FlutterSecureStorage(),
        );
        await repository.save(buildTestPairedGateway(relayPassword: 'old'));

        await repository.save(buildTestPairedGateway());

        final loaded = await repository.load();
        expect(loaded, isNotNull);
        expect(loaded!.relayPassword, isNull);
      },
    );

    test('should remove all stored credential keys on clear', () async {
      const storage = FlutterSecureStorage();
      const repository = SecureStorageCredentialRepository(storage: storage);
      await repository.save(buildTestPairedGateway(relayPassword: 'secret'));

      await repository.clear();

      expect(await repository.load(), isNull);
      expect(await storage.readAll(), isEmpty);
    });

    test('should return null when stored key bytes are corrupted', () async {
      FlutterSecureStorage.setMockInitialValues({
        secureStorageKeyRelayUrl: 'wss://relay.example.com',
        secureStorageKeyMailboxId: 'mb-1',
        secureStorageKeyPluginPublicKey: 'not-valid-key',
        secureStorageKeyDeviceId: 'dev-1',
        secureStorageKeyDeviceSecret: 'not-valid-key',
        secureStorageKeyPreviewKey: 'not-valid-key',
        secureStorageKeyGatewayFingerprint: '3F9AC21B77E04D18',
        secureStorageKeyDeviceName: 'iPhone',
      });
      const repository = SecureStorageCredentialRepository(
        storage: FlutterSecureStorage(),
      );

      expect(await repository.load(), isNull);
    });
  });
}
