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
    late Map<String, int> reads;
    String? enabled;
    setUp(() {
      enabled = pairing;
      posted = [];
      reads = {};
    });
    AndroidPushHandler handler(Future<String?> Function(String) read) =>
        AndroidPushHandler(
          decoder: decoder,
          binding: PushBinding(sha256),
          enabledPairing: () async => enabled,
          read: read,
          post: (notice, _) async => posted.add(notice),
          dismissRead: (_, positions) async => reads.addAll(positions),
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

    test('should handle a read silently even with a locked keystore', () async {
      final receiver = handler(
        (_) async => throw PlatformException(code: 'locked'),
      );
      await receiver.deliver({
        'pairing': pairing,
        'conversation_id': 'abc',
        'kind': 'read',
        'message_id': '42',
      });
      await receiver.deliver({
        'pairing': pairing,
        'conversation_id': 'inbox',
        'kind': 'read',
        'message_id': '9',
      });
      expect(reads, {'abc': 42, 'inbox': 9});
      expect(posted, isEmpty);
    });

    test('should ignore malformed and stale read updates', () async {
      final receiver = handler((_) async => null);
      const read = {
        'pairing': pairing,
        'conversation_id': 'abc',
        'kind': 'read',
        'message_id': '42',
      };
      for (final id in [null, '0', '-1', '0x10', 42, '42.0']) {
        await receiver.deliver({...read, 'message_id': id});
      }
      await receiver.deliver({...read, 'conversation_id': 'Inbox'});
      await receiver.deliver({...read, 'challenge': 'unexpected'});
      enabled = null;
      await receiver.deliver(read);
      expect(reads, isEmpty);
      expect(posted, isEmpty);
    });

    test('should keep the message id when a reply preview fails', () async {
      await handler((_) async => throw PlatformException(code: 'locked'))
          .deliver({...reply, 'message_id': '42'});
      expect(posted.single.messageId, 42);
    });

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
