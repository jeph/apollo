import 'package:apollo/notifications/data/android_push_handler.dart';
import 'package:apollo/notifications/data/push_preview_decoder.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/pairing/data/secure_storage_credential_repository.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Background notifications', () {
    const reply = {
      'conversation_id': 'abc',
      'kind': 'reply',
      'preview': 'broken',
      'tag': 'ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0',
    };
    final decoder = PushPreviewDecoder(sha256: CryptographySha256Digest());
    late List<SystemNotice> posted;
    String? device;
    setUp(() {
      device = 'phone';
      posted = [];
    });
    AndroidPushHandler handler(Future<String?> Function(String) read) =>
        AndroidPushHandler(
          decoder: decoder,
          enabledDevice: () async => device,
          read: read,
          post: (notice) async => posted.add(notice),
        );

    test('should show fixed text when the keystore is locked', () async {
      final receiver = handler(
        (_) async => throw PlatformException(code: 'locked'),
      );
      await receiver.deliver(reply);
      expect(posted.single.body, 'New reply');
      expect(posted.single.destination, 'abc');
    });
    test('should drop a push after unpair during key lookup', () async {
      final receiver = handler((field) async {
        if (field == secureStorageKeyDeviceId) return 'phone';
        device = null;
        return null;
      });
      await receiver.deliver(reply);
      expect(posted, isEmpty);
    });
    test('should never notify for a different pairing', () async {
      await handler((_) async => 'different').deliver(reply);
      expect(posted, isEmpty);
    });
    test('should ignore messages without consent', () async {
      device = null;
      await handler((_) async => 'phone').deliver(reply);
      expect(posted, isEmpty);
    });
  });
}
