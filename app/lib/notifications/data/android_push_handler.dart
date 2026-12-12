import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/data/firebase_push_messaging.dart';
import 'package:apollo/notifications/data/push_preview_decoder.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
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
  const storage = FlutterSecureStorage();
  final consent = PushConsent(SharedPreferencesAsync());
  final notifications = AndroidNotifications(FlutterLocalNotificationsPlugin());
  final handler = AndroidPushHandler(
    decoder: PushPreviewDecoder(sha256: CryptographySha256Digest()),
    enabledDevice: consent.load,
    read: (key) => storage.read(key: key),
    post: (notice) async {
      await notifications.initialize();
      await notifications.show(notice);
    },
  );
  try {
    await handler.deliver(message.data);
  } on PlatformException {
    return;
  }
}

final class AndroidPushHandler {
  const new({
    required this._decoder,
    required this._enabledDevice,
    required this._read,
    required this._post,
  });

  final PushPreviewDecoder _decoder;
  final Future<String?> Function() _enabledDevice;
  final Future<String?> Function(String) _read;
  final Future<void> Function(SystemNotice) _post;

  Future<Uint8List?> _previewKey(Map<String, Object?> data) async {
    if (data['preview'] is! String) return null;
    final stored = await _read(secureStorageKeyPreviewKey);
    if (stored == null) return null;
    return tryDecodeBase64UrlFixedLength(stored, pairingKeyByteLength);
  }

  Future<void> deliver(Map<String, Object?> data) async {
    final device = await _enabledDevice();
    if (device == null) return;
    Uint8List? key;
    try {
      if (device != await _read(secureStorageKeyDeviceId)) return;
      key = await _previewKey(data);
    } on PlatformException {
      key = null;
    }
    final notice = await _decoder.decode(data, key: key);
    if (notice == null || await _enabledDevice() != device) return;
    await _post(notice);
  }
}
