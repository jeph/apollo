import 'dart:async';

import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final class AndroidNotifications {
  new(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;
  final _opened = StreamController<PushTap>.broadcast();
  var _launchConsumed = false;

  Stream<PushTap> get opened => _opened.stream;

  Future<void> initialize() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_apollo_notification'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final destination = _destination(response.payload);
        if (destination != null) _opened.add(destination);
      },
    );
  }

  Future<PushTap?> initialDestination() async {
    if (_launchConsumed) return null;
    _launchConsumed = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch == null || !launch.didNotificationLaunchApp) return null;
    return _destination(launch.notificationResponse?.payload);
  }

  Future<void> show(SystemNotice notice, String pairing) => _plugin.show(
    id: notice.id,
    title: notice.title,
    body: notice.body,
    payload: '$pairing:${notice.destination}',
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        notice.waiting ? 'waiting' : 'messages',
        notice.waiting ? 'Waiting for your input' : 'Messages',
        tag: notice.tag,
        importance: notice.waiting
            ? Importance.high
            : Importance.defaultImportance,
        priority: notice.waiting ? Priority.high : Priority.defaultPriority,
        category: AndroidNotificationCategory.message,
        visibility: NotificationVisibility.private,
        styleInformation: BigTextStyleInformation(notice.body),
      ),
    ),
  );

  Future<void> clear() => _plugin.cancelAll();
}

PushTap? _destination(String? payload) {
  if (payload?.split(':') case [final pairing, final id]
      when validPushNonce(pairing) &&
          (id == inboxConversationId || isValidConversationId(id))) {
    return (pairing: pairing, destination: id);
  }
  return null;
}
