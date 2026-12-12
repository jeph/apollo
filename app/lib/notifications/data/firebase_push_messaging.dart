import 'dart:async';

import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/data/push_destination.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class PushConsent {
  const new(this._preferences);

  static const _key = 'apollo.push_device';
  final SharedPreferencesAsync _preferences;

  Future<String?> load() async {
    try {
      return await _preferences.getString(_key);
    } on PlatformException {
      return null;
    }
  }

  Future<void> save(String? id) async {
    try {
      if (id == null) {
        await _preferences.remove(_key);
        return;
      }
      await _preferences.setString(_key, id);
    } on PlatformException {
      throw const MessagingUnavailable();
    }
  }
}

final class FirebasePushMessaging implements PushMessaging {
  const new(this._client, this._notifications);

  final FirebaseMessaging _client;
  final AndroidNotifications? _notifications;

  static Future<FirebasePushMessaging?> initialize({
    required AndroidNotifications? notifications,
  }) async {
    try {
      await Firebase.initializeApp();
      await notifications?.initialize();
      return FirebasePushMessaging(FirebaseMessaging.instance, notifications);
    } on FirebaseException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Stream<String?> get registrations => Stream<String?>.multi((output) {
    final active = _client.onRegistered.listen(
      (id) => output.add('fid/$id'),
      onError: output.addError,
    );
    final retired = _client.onUnregistered.listen(
      (_) => output.add(null),
      onError: output.addError,
    );
    output.onCancel = () async {
      await active.cancel();
      await retired.cancel();
    };
  });

  @override
  Stream<String> get opened =>
      _notifications?.opened ??
      FirebaseMessaging.onMessageOpenedApp
          .map((event) => pushDestination(event.data))
          .where((id) => id != null)
          .cast<String>();

  @override
  Future<String?> initialDestination() => _call(() async {
    final notifications = _notifications;
    if (notifications != null) return await notifications.initialDestination();
    final event = await _client.getInitialMessage();
    return event == null ? null : pushDestination(event.data);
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
  Future<void> register() => _call(() async {
    if (!_client.isAutoInitEnabled) await _client.setAutoInitEnabled(true);
    await _client.register();
  });

  @override
  Future<void> disable() => _call(() async {
    await _notifications?.clear();
    if (!_client.isAutoInitEnabled) return;
    await _client.setAutoInitEnabled(false);
    await _client.unregister();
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
