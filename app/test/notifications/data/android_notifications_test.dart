import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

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

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      launch = null;
      posted = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'initialize':
            return true;
          case 'show':
            posted.add(call.arguments as Map<Object?, Object?>);
          case 'cancelAll':
            posted.clear();
          case 'getNotificationAppLaunchDetails':
            return launch;
        }
        return null;
      });
      notifications = AndroidNotifications(FlutterLocalNotificationsPlugin());
      await notifications.initialize();
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
      debugDefaultTargetPlatformOverride = null;
    });

    const waiting = SystemNotice(
      destination: 'chat-7',
      tag: 'conversation-tag',
      id: 702,
      title: 'Waiting for your answer',
      body: 'Choose a city\nZürich or 東京?',
      waiting: true,
    );

    test('should replace a high priority prompt with its timeout', () async {
      const timeout = SystemNotice(
        destination: 'chat-7',
        tag: 'conversation-tag',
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
          containsPair('tag', 'conversation-tag'),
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
          containsPair('tag', 'conversation-tag'),
          containsPair('importance', Importance.defaultImportance.value),
          containsPair('priority', Priority.defaultPriority.value),
        ),
      );
      expect(expiry['channelId'], isNot(prompt['channelId']));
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
