import 'dart:async';

import 'package:apollo/notifications/data/push_destination.dart';
import 'package:apollo/notifications/domain/local_notifications.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class MacNotifications(final SharedPreferencesAsync _preferences)
    implements LocalNotificationCenter {
  static const _key = 'apollo.notifications.pairing';
  final _plugin = MacOSFlutterLocalNotificationsPlugin();
  final _opened = StreamController<PushTap>.broadcast();
  bool _launchConsumed = false;

  Future<void> initialize() => _call(() async {
    await _plugin.initialize(
      settings: const DarwinInitializationSettings(
        requestAlertPermission: false,
        requestSoundPermission: false,
        requestBadgePermission: false,
      ),
      onDidReceiveNotificationResponse: (response) {
        if (localDestination(response.payload) case final tap?) {
          _opened.add(tap);
        }
      },
    );
  });

  @override
  Future<String?> consent() => _call(() => _preferences.getString(_key));

  @override
  Future<void> saveConsent(String? pairing) => _call(
    () => pairing == null
        ? _preferences.remove(_key)
        : _preferences.setString(_key, pairing),
  );

  @override
  Future<bool> requestPermission() => _call(
    () async =>
        await _plugin.requestPermissions(alert: true, sound: true) ?? false,
  );

  @override
  Future<bool> isEnabled() =>
      _call(() async => (await _plugin.checkPermissions())?.isEnabled ?? false);

  @override
  Future<void> openSettings() => _call(() async {
    await _plugin.openAppNotificationSettings();
  });

  @override
  Stream<PushTap> get opened => _opened.stream;

  @override
  Future<PushTap?> initialDestination() => _call(() async {
    if (_launchConsumed) return null;
    _launchConsumed = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch == null || !launch.didNotificationLaunchApp) return null;
    return localDestination(launch.notificationResponse?.payload);
  });

  @override
  Future<void> show(
    String pairing,
    PostedNotice notice,
    String title,
    String body,
  ) => _call(
    () => _plugin.show(
      id: notice.id,
      title: title,
      body: body,
      payload: [
        pairing,
        notice.destination,
        notice.messageId ?? '',
        ?notice.promptId,
      ].join(':'),
      notificationDetails: const DarwinNotificationDetails(),
    ),
  );

  @override
  Future<List<PostedNotice>> posted(String pairing) => _call(() async {
    final posted = <PostedNotice>[];
    for (final item in await _plugin.getActiveNotifications()) {
      if (item.payload?.split(':')
          case [final owner, final chat, final message, ...final prompt]
          when owner == pairing && item.id != null) {
        posted.add((
          id: item.id!,
          destination: chat,
          messageId: int.tryParse(message),
          promptId: prompt.isEmpty ? null : prompt.join(':'),
        ));
      }
    }
    return posted;
  });

  @override
  Future<void> cancel(int id) => _call(() => _plugin.cancel(id: id));

  @override
  Future<void> clear() => _call(_plugin.cancelAll);

  Future<T> _call<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on PlatformException {
      throw const MessagingUnavailable();
    }
  }
}
