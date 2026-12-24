import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/data/push_destination.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:firebase_app_installations/firebase_app_installations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';

final class FirebasePushMessaging implements PushMessaging {
  const new(this._client, this._installations, this._notifications);

  final FirebaseMessaging _client;
  final FirebaseInstallations _installations;
  final AndroidNotifications? _notifications;

  static Future<FirebasePushMessaging?> initialize({
    required AndroidNotifications? notifications,
  }) async {
    try {
      await Firebase.initializeApp();
      await notifications?.initialize();
      return FirebasePushMessaging(
        FirebaseMessaging.instance,
        FirebaseInstallations.instance,
        notifications,
      );
    } on FirebaseException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  bool get autoInitEnabled => _client.isAutoInitEnabled;

  @override
  Stream<String> get registered => _client.onRegistered;

  @override
  Stream<String> get unregistered => _client.onUnregistered;

  @override
  Stream<PushChallenge> get challenges => FirebaseMessaging.onMessage
      .where((message) => message.notification == null)
      .map((message) => pushChallenge(message.data))
      .where((challenge) => challenge != null)
      .cast<PushChallenge>();

  @override
  Stream<PushRead> get reads => _notifications == null
      ? const Stream.empty()
      : FirebaseMessaging.onMessage
            .map((message) => pushRead(message.data))
            .where((read) => read != null)
            .cast<PushRead>();

  @override
  Future<void> dismissRead(String pairing, Map<String, int> reads) =>
      _call(() async {
        final notifications = _notifications;
        if (notifications != null) {
          return await notifications.dismissRead(pairing, reads);
        }
        await const MethodChannel('apollo/notifications').invokeMethod<void>(
          'dismissRead',
          {'pairing': pairing, 'reads': reads},
        );
      });

  @override
  Future<void> dismissAnswered(String pairing, Set<String> unanswered) =>
      _call(() async {
        await _notifications?.dismissAnswered(pairing, unanswered);
      });

  @override
  Stream<PushTap> get opened =>
      _notifications?.opened ??
      FirebaseMessaging.onMessageOpenedApp
          .map((event) => pushTap(event.data))
          .where((tap) => tap != null)
          .cast<PushTap>();

  @override
  Future<PushTap?> initialDestination() => _call(() async {
    final notifications = _notifications;
    if (notifications != null) return await notifications.initialDestination();
    final event = await _client.getInitialMessage();
    return event == null ? null : pushTap(event.data);
  });

  @override
  Future<bool> requestPermission() => _call(() async {
    return _authorized(await _client.requestPermission());
  });

  @override
  Future<bool> isEnabled() =>
      _call(() async => _authorized(await _client.getNotificationSettings()));

  bool _authorized(NotificationSettings settings) =>
      switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => true,
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently ||
        AuthorizationStatus.notDetermined => false,
      };

  @override
  Future<String> installationId() => _call(_installations.getId);

  @override
  Future<void> register() => _call(() async {
    if (_notifications == null && (await _client.getAPNSToken()) == null) {
      throw const MessagingUnavailable();
    }
    if (!_client.isAutoInitEnabled) await _client.setAutoInitEnabled(true);
    await _client.register();
  });

  @override
  Future<void> disable() => _call(() async {
    await _client.setAutoInitEnabled(false);
    await _client.unregister();
    await _installations.delete();
  });

  @override
  Future<void> clearNotifications() => _call(() async {
    final notifications = _notifications;
    if (notifications != null) return await notifications.clear();
    await const MethodChannel('apollo/notifications')
        .invokeMethod<void>('clear');
  });

  Future<T> _call<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on FirebaseException {
      throw const MessagingUnavailable();
    } on PlatformException {
      throw const MessagingUnavailable();
    }
  }
}
