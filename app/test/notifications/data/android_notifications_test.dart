import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/domain/approval_action.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  group('AndroidNotifications', () {
    const pairing = 'YdrCrJsz1LoQzrL_7dirNHTGB1cD-XzgWNePbzuaATY';
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late AndroidNotifications notifications;
    late List<Map<Object?, Object?>> posted;
    Map<String, Object?>? launch;

    Map<String, Object?> response(String? payload) => {
      'notificationResponseType': 0,
      'payload': payload,
    };

    Future<void> tap(String? payload) async {
      final call = MethodCall(
        'didReceiveNotificationResponse',
        response(payload),
      );
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(call),
        null,
      );
    }

    Object? android(Map<Object?, Object?> item, String key) =>
        (item['platformSpecifics']! as Map<Object?, Object?>)[key];

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      launch = null;
      posted = [];
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'initialize':
            return true;
          case 'show':
            posted.add(call.arguments as Map<Object?, Object?>);
          case 'getActiveNotifications':
            return [
              for (final item in posted)
                {
                  'id': item['id'],
                  'tag': android(item, 'tag'),
                  'channelId': android(item, 'channelId'),
                },
            ];
          case 'cancel':
            final args = call.arguments! as Map<Object?, Object?>;
            posted.removeWhere(
              (item) =>
                  item['id'] == args['id'] &&
                  android(item, 'tag') == args['tag'],
            );
          case 'cancelAll':
            posted.clear();
          case 'getNotificationAppLaunchDetails':
            return launch;
        }
        return null;
      });
      notifications = AndroidNotifications(
        FlutterLocalNotificationsPlugin(),
        SharedPreferencesAsync(),
        onAction: _ignoreAction,
      );
      await notifications.initialize();
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
      debugDefaultTargetPlatformOverride = null;
    });

    const waiting = SystemNotice(
      destination: 'chat-7',
      id: 702,
      title: 'Waiting for your answer',
      body: 'Choose a city\nZürich or 東京?',
      waiting: true,
    );

    test('should replace a high priority prompt with its timeout', () async {
      const timeout = SystemNotice(
        destination: 'chat-7',
        id: 702,
        title: 'Question timed out',
        body: 'The question expired.',
        waiting: false,
      );

      await notifications.show(waiting, pairing);
      await notifications.show(timeout, pairing);

      final prompt =
          posted.first['platformSpecifics']! as Map<Object?, Object?>;
      final expiry = posted.last['platformSpecifics']! as Map<Object?, Object?>;
      expect(posted, [
        {
          'id': 702,
          'payload': '$pairing:chat-7',
          'title': waiting.title,
          'body': waiting.body,
          'platformSpecifics': prompt,
        },
        {
          'id': 702,
          'payload': '$pairing:chat-7',
          'title': timeout.title,
          'body': timeout.body,
          'platformSpecifics': expiry,
        },
      ]);
      expect(
        prompt,
        allOf(
          containsPair('tag', 'notice:$pairing:chat-7'),
          containsPair('importance', Importance.high.value),
          containsPair('priority', Priority.high.value),
          containsPair(
            'styleInformation',
            containsPair('bigText', waiting.body),
          ),
        ),
      );
      expect(
        expiry,
        allOf(
          containsPair('tag', 'notice:$pairing:chat-7'),
          containsPair('importance', Importance.defaultImportance.value),
          containsPair('priority', Priority.defaultPriority.value),
        ),
      );
      expect(expiry['channelId'], isNot(prompt['channelId']));
    });

    test('should turn an approval button into a matching answer', () async {
      await notifications.show(
        const SystemNotice(
          destination: 'chat-7',
          id: 702,
          title: 'Approval needed · Trip',
          body: 'rm notes.txt',
          waiting: true,
          approval: (
            promptId: 'approval:req:9',
            approveLabel: 'Allow Once',
            denyLabel: 'Deny',
          ),
        ),
        pairing,
      );

      final details =
          posted.single['platformSpecifics']! as Map<Object?, Object?>;
      final buttons = (details['actions']! as List<Object?>)
          .cast<Map<Object?, Object?>>();
      final payload = posted.single['payload']! as String;
      ApprovalAction? press(Object? id) => approvalAction(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: id as String?,
          payload: payload,
        ),
      );

      expect(
        {for (final item in buttons) item['title']: press(item['id'])},
        {
          'Allow Once': (
            pairing: pairing,
            conversationId: 'chat-7',
            promptId: 'approval:req:9',
            decision: ApprovalDecision.once,
          ),
          'Deny': (
            pairing: pairing,
            conversationId: 'chat-7',
            promptId: 'approval:req:9',
            decision: ApprovalDecision.deny,
          ),
        },
      );
      expect(press('always'), isNull);

      final opened = notifications.opened.first;
      await tap(payload);
      expect(await opened, (pairing: pairing, destination: 'chat-7'));
    });

    SystemNotice reply(int id, {String chat = 'chat-7'}) => SystemNotice(
      destination: chat,
      id: 702,
      title: 'Trip',
      body: '$chat reply $id',
      waiting: false,
      messageId: id,
    );

    test(
      'should preserve a later reply, a prompt and other chats and pairings',
      () async {
        await notifications.show(reply(42), pairing);
        await notifications.show(waiting, pairing);
        await notifications.show(reply(43), pairing);
        await notifications.show(reply(5, chat: 'chat-8'), pairing);
        await notifications.show(reply(6), 'other');
        await notifications.dismissRead(pairing, {'chat-7': 42});
        expect(posted.map((item) => item['body']), [
          waiting.body,
          'chat-7 reply 43',
          'chat-8 reply 5',
          'chat-7 reply 6',
        ]);
        await notifications.dismissRead(pairing, {'chat-7': 43, 'chat-8': 6});
        expect(posted.map((item) => item['body']), [
          waiting.body,
          'chat-7 reply 6',
        ]);
      },
    );

    test('should take back only the prompts that have an answer', () async {
      SystemNotice prompt(String chat) => SystemNotice(
        destination: chat,
        id: chat.hashCode,
        title: chat,
        body: '$chat asks',
        waiting: true,
      );
      const timeout = SystemNotice(
        destination: 'chat-9',
        id: 709,
        title: 'chat-9',
        body: 'The question timed out',
        waiting: false,
      );
      await notifications.show(prompt('chat-7'), pairing);
      await notifications.show(prompt('chat-8'), pairing);
      await notifications.show(prompt('chat-7'), 'other');
      await notifications.show(timeout, pairing);
      await notifications.show(reply(42), pairing);

      await notifications.dismissAnswered(pairing, {'chat-8'});

      expect(posted.map((item) => item['body']), [
        'chat-8 asks',
        'chat-7 asks',
        'The question timed out',
        'chat-7 reply 42',
      ]);
    });

    test('should never restore a reply delivered after its read', () async {
      await notifications.dismissRead(pairing, {'chat-7': 43});
      await notifications.dismissRead(pairing, {'chat-7': 42});
      await notifications.show(reply(43), pairing);
      expect(posted, isEmpty);
      await notifications.show(reply(45), pairing);
      await notifications.show(reply(44), pairing);
      expect(posted.single['body'], 'chat-7 reply 45');
    });

    test('should keep a newer Inbox alert and suppress late cards', () async {
      await notifications.show(reply(8, chat: 'inbox'), pairing);
      await notifications.show(reply(9, chat: 'inbox'), pairing);
      await notifications.show(reply(8), pairing);
      await notifications.dismissRead(pairing, {'inbox': 8});
      expect(posted.map((item) => item['payload']), [
        '$pairing:inbox',
        '$pairing:chat-7',
      ]);

      await notifications.dismissRead(pairing, {'inbox': 9});
      await notifications.show(reply(8, chat: 'inbox'), pairing);
      expect(posted.single['payload'], '$pairing:chat-7');
    });

    test('should clear posted notifications', () async {
      await notifications.show(waiting, pairing);
      expect(posted, isNotEmpty);

      await notifications.clear();

      expect(posted, isEmpty);
    });

    test('should open only inbox and valid chat taps while running', () async {
      final opened = <PushTap>[];
      final subscription = notifications.opened.listen(opened.add);
      addTearDown(subscription.cancel);

      await tap(null);
      await tap('');
      await tap('../settings');
      await tap('inbox');
      await tap('chat-7');

      await tap('$pairing:../settings');
      await tap('wrong:inbox');
      await tap('$pairing:inbox');
      await tap('$pairing:chat-7');

      expect(opened, [
        (pairing: pairing, destination: 'inbox'),
        (pairing: pairing, destination: 'chat-7'),
      ]);
    });

    test('should consume a launch tap once across concurrent reads', () async {
      launch = {
        'notificationLaunchedApp': true,
        'notificationResponse': response('$pairing:chat-7'),
      };

      final destinations = await Future.wait([
        notifications.initialDestination(),
        notifications.initialDestination(),
      ]);

      expect(destinations, [(pairing: pairing, destination: 'chat-7'), null]);
    });

    test('should discard a malformed launch destination', () async {
      launch = {
        'notificationLaunchedApp': true,
        'notificationResponse': response('$pairing: chat-7'),
      };

      expect(await notifications.initialDestination(), isNull);
    });

    test('should ignore stale tap data on a normal launch', () async {
      launch = {
        'notificationLaunchedApp': false,
        'notificationResponse': response('$pairing:chat-7'),
      };

      expect(await notifications.initialDestination(), isNull);
    });
  });
}

void _ignoreAction(NotificationResponse _) {}
