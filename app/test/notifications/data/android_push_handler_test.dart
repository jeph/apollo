import 'package:apollo/notifications/data/android_push_handler.dart';
import 'package:apollo/notifications/data/push_preview_decoder.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/pairing/data/secure_storage_credential_repository.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Background notifications', () {
    const pairing = 'YdrCrJsz1LoQzrL_7dirNHTGB1cD-XzgWNePbzuaATY';
    const reply = {
      'pairing': pairing,
      'conversation_id': 'abc',
      'kind': 'reply',
      'preview': 'broken',
      'tag': 'ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0',
    };
    final sha256 = CryptographySha256Digest();
    final decoder = PushPreviewDecoder(sha256: sha256);
    late List<SystemNotice> posted;
    String? enabled;
    setUp(() {
      enabled = pairing;
      posted = [];
    });
    AndroidPushHandler handler(Future<String?> Function(String) read) =>
        AndroidPushHandler(
          decoder: decoder,
          binding: PushBinding(sha256),
          enabledPairing: () async => enabled,
          read: read,
          post: (notice, _) async => posted.add(notice),
        );

    test(
      'should deliver only to the matching mailbox and opted-in device',
      () async {
        final receiver = handler(
          (field) async => switch (field) {
            secureStorageKeyMailboxId => 'mailbox',
            secureStorageKeyDeviceId => 'phone',
            _ => null,
          },
        );
        await receiver.deliver(reply);
        expect(
          (posted.single.destination, posted.single.body),
          ('abc', 'New reply'),
        );
      },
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
        if (field == secureStorageKeyMailboxId) return 'mailbox';
        if (field == secureStorageKeyDeviceId) return 'phone';
        enabled = null;
        return null;
      });
      await receiver.deliver(reply);
      expect(posted, isEmpty);
    });
    test('should never notify for a different pairing', () async {
      await handler((_) async => 'different').deliver(reply);
      expect(posted, isEmpty);
    });
    test(
      'should reject stale pairing tags even with a locked keystore',
      () async {
        final receiver = handler(
          (_) async => throw PlatformException(code: 'locked'),
        );
        await receiver.deliver({
          ...reply,
          'pairing': 'moItc71fDGDuj0ea-hr0hO4C_EGFccLYMfduD_42ubY',
        });
        expect(posted, isEmpty);
      },
    );
    test(
      'should ignore authorization requests without posting a notice',
      () async {
        await handler((_) async => throw PlatformException(code: 'locked'))
            .deliver({...reply, 'push_request': 'unexpected'});
        expect(posted, isEmpty);
      },
    );
    test('should ignore messages without consent', () async {
      enabled = null;
      await handler((_) async => 'phone').deliver(reply);
      expect(posted, isEmpty);
    });
  });
}
