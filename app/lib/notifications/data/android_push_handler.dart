import 'package:apollo/assistant/data/shared_preferences_assistant_bubble.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/data/approval_response.dart';
import 'package:apollo/notifications/data/push_consent.dart';
import 'package:apollo/notifications/data/push_destination.dart';
import 'package:apollo/notifications/data/push_preview_decoder.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/overlay/data/android_bubbles.dart';
import 'package:apollo/pairing/data/secure_storage_credential_repository.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

@pragma('vm:entry-point')
Future<void> receiveBackgroundPush(RemoteMessage message) async {
  if (message.data.containsKey('push_request')) return;
  const storage = FlutterSecureStorage();
  final sha256 = CryptographySha256Digest();
  final binding = PushBinding(sha256);
  final preferences = SharedPreferencesAsync();
  final consent = PushConsent(preferences);
  final notifications = AndroidNotifications(
    FlutterLocalNotificationsPlugin(),
    preferences,
    onAction: receiveApprovalAction,
  );
  final assistantBubble = SharedPreferencesAssistantBubble();
  final handler = AndroidPushHandler(
    decoder: PushPreviewDecoder(sha256: sha256),
    binding: binding,
    enabledPairing: () async => (await consent.load()).enabledPairing,
    read: (key) => storage.read(key: key),
    dismissRead: (pairing, reads) async {
      for (final MapEntry(key: id, value: throughId) in reads.entries) {
        await assistantBubble.markRead(id, throughId);
      }
      await notifications.dismissRead(pairing, reads);
    },
    post: (notice, pairing) async {
      if (!await notifications.show(notice, pairing)) return;
      if (notice.destination != inboxConversationId) {
        await assistantBubble.addNews(notice.destination, (
          at: DateTime.now(),
          messageId: notice.messageId,
        ));
      }
      if (message.data['kind'] == 'reply' ||
          message.data['kind'] == 'failure') {
        await recordBubbleNotification(notice.destination);
      }
    },
  );
  try {
    await notifications.initialize();
    await handler.deliver(message.data);
  } on PlatformException {
    return;
  } on MessagingUnavailable {
    return;
  }
}

final class AndroidPushHandler {
  const new({
    required this._decoder,
    required this._binding,
    required this._enabledPairing,
    required this._read,
    required this._post,
    required this._dismissRead,
  });

  final PushPreviewDecoder _decoder;
  final PushBinding _binding;
  final Future<String?> Function() _enabledPairing;
  final Future<String?> Function(String) _read;
  final Future<void> Function(SystemNotice, String) _post;
  final Future<void> Function(String, Map<String, int>) _dismissRead;

  Future<Uint8List?> _previewKey(Map<String, Object?> data) async {
    if (data['preview'] is! String) return null;
    final stored = await _read(secureStorageKeyPreviewKey);
    if (stored == null) return null;
    return tryDecodeBase64UrlFixedLength(stored, pairingKeyByteLength);
  }

  Future<void> deliver(Map<String, Object?> data) async {
    if (pushRead(data) case final read?) {
      if (read.pairing == await _enabledPairing()) {
        await _dismissRead(read.pairing, {read.conversationId: read.throughId});
      }
      return;
    }
    final tap = pushTap(data);
    if (tap == null || tap.pairing != await _enabledPairing()) return;
    Uint8List? key;
    try {
      final mailbox = await _read(secureStorageKeyMailboxId);
      final device = await _read(secureStorageKeyDeviceId);
      if (mailbox == null ||
          device == null ||
          tap.pairing != await _binding.pairing(mailbox, device)) {
        return;
      }
      key = await _previewKey(data);
    } on PlatformException {
      key = null;
    }
    final notice = await _decoder.decode(data, key: key);
    if (notice == null || tap.pairing != await _enabledPairing()) return;
    await _post(notice, tap.pairing);
  }
}
