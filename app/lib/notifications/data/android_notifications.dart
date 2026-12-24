import 'dart:async';

import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/notifications/domain/approval_action.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _waitingChannel = 'waiting';

final class AndroidNotifications {
  new(this._plugin, this._preferences, {required this._onAction});

  final FlutterLocalNotificationsPlugin _plugin;
  final SharedPreferencesAsync _preferences;
  final DidReceiveBackgroundNotificationResponseCallback _onAction;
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
      onDidReceiveBackgroundNotificationResponse: _onAction,
    );
  }

  Future<PushTap?> initialDestination() async {
    if (_launchConsumed) return null;
    _launchConsumed = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch == null || !launch.didNotificationLaunchApp) return null;
    return _destination(launch.notificationResponse?.payload);
  }

  Future<bool> show(SystemNotice notice, String pairing) async {
    final messageId = notice.messageId;
    final approval = notice.approval;
    final key = _readKey(pairing, notice.destination);
    final tag = messageId == null
        ? 'notice:$pairing:${notice.destination}'
        : '$key:$messageId';
    if (messageId != null &&
        (await _preferences.getInt(key) ?? 0) >= messageId) {
      return false;
    }
    await _plugin.show(
      id: notice.id,
      title: notice.title,
      body: notice.body,
      payload: [pairing, notice.destination, ?approval?.promptId].join(':'),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          notice.waiting ? _waitingChannel : 'messages',
          notice.waiting ? 'Waiting for your input' : 'Messages',
          tag: tag,
          importance: notice.waiting
              ? Importance.high
              : Importance.defaultImportance,
          priority: notice.waiting ? Priority.high : Priority.defaultPriority,
          category: AndroidNotificationCategory.message,
          visibility: NotificationVisibility.private,
          styleInformation: BigTextStyleInformation(notice.body),
          actions: [
            if (approval != null) ...[
              AndroidNotificationAction(
                ApprovalDecision.once.name,
                approval.approveLabel,
              ),
              AndroidNotificationAction(
                ApprovalDecision.deny.name,
                approval.denyLabel,
              ),
            ],
          ],
        ),
      ),
    );
    if (messageId == null) return true;
    if ((await _preferences.getInt(key) ?? 0) >= messageId) {
      await _plugin.cancel(id: notice.id, tag: tag);
      return false;
    }
    final active = await _plugin.getActiveNotifications();
    var latest = messageId;
    for (final notification in active) {
      final other = notification.tag;
      if (other == null || !other.startsWith('$key:')) continue;
      final id = int.tryParse(other.substring(key.length + 1));
      if (id != null && id > latest) latest = id;
    }
    await _remove(active, pairing, {notice.destination: latest - 1});
    return latest == messageId;
  }

  String _readKey(String pairing, String conversation) =>
      'reply:$pairing:$conversation';

  Future<void> dismissRead(String pairing, Map<String, int> reads) async {
    final keys = {
      for (final entry in reads.entries)
        _readKey(pairing, entry.key): entry.value,
    };
    final previous = await _preferences.getAll(allowList: keys.keys.toSet());
    await Future.wait([
      for (final entry in keys.entries)
        if ((previous[entry.key] as int? ?? 0) < entry.value)
          _preferences.setInt(entry.key, entry.value),
    ]);
    await _remove(await _plugin.getActiveNotifications(), pairing, reads);
  }

  Future<void> dismissAnswered(String pairing, Set<String> unanswered) async {
    for (final notification in await _plugin.getActiveNotifications()) {
      if (notification.channelId != _waitingChannel) continue;
      if (notification.tag?.split(':') case ['notice', final owner, final chat]
          when owner == pairing && !unanswered.contains(chat)) {
        await _plugin.cancel(id: notification.id!, tag: notification.tag);
      }
    }
  }

  Future<void> _remove(
    List<ActiveNotification> active,
    String pairing,
    Map<String, int> reads,
  ) async {
    for (final notification in active) {
      final id = notification.id;
      final tag = notification.tag;
      if (id == null || tag == null) continue;
      if (tag.split(':') case ['reply', final owner, final chat, final raw]
          when owner == pairing) {
        final message = int.tryParse(raw);
        if (message != null && message <= (reads[chat] ?? 0)) {
          await _plugin.cancel(id: id, tag: tag);
        }
      }
    }
  }

  Future<void> clear() async {
    await _plugin.cancelAll();
    final keys = (await _preferences.getKeys())
        .where((key) => key.startsWith('reply:'))
        .toSet();
    if (keys.isNotEmpty) await _preferences.clear(allowList: keys);
  }
}

PushTap? _destination(String? payload) {
  if (payload?.split(':') case [final pairing, final id, ...]
      when validPushNonce(pairing) &&
          (id == inboxConversationId || isValidConversationId(id))) {
    return (pairing: pairing, destination: id);
  }
  return null;
}

ApprovalAction? approvalAction(NotificationResponse response) {
  final decision = ApprovalDecision.values.asNameMap()[response.actionId];
  final tap = _destination(response.payload);
  if (decision == null || tap == null) return null;
  final promptId = response.payload!.split(':').skip(2).join(':');
  if (!isValidPromptId(promptId)) return null;
  return (
    pairing: tap.pairing,
    conversationId: tap.destination,
    promptId: promptId,
    decision: decision,
  );
}
