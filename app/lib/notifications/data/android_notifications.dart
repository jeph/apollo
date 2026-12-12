import 'dart:async';

import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final class AndroidNotifications {
  new(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;
  final _opened = StreamController<String>.broadcast();
  var _launchConsumed = false;

  Stream<String> get opened => _opened.stream;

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

  Future<String?> initialDestination() async {
    if (_launchConsumed) return null;
    _launchConsumed = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch == null || !launch.didNotificationLaunchApp) return null;
    return _destination(launch.notificationResponse?.payload);
  }

  Future<void> show(SystemNotice notice) => _plugin.show(
    id: notice.id,
    title: notice.title,
    body: notice.body,
    payload: notice.destination,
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

String? _destination(String? payload) {
  if (payload == inboxConversationId) return payload;
  return payload != null && isValidConversationId(payload) ? payload : null;
}
