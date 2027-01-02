import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/data/mac_notifications.dart';
import 'package:apollo/notifications/domain/local_notifications.dart';
import 'package:apollo/notifications/presentation/notification_switch.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Notifications while Apollo runs', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final gateway = buildTestPairedGateway();
    final now = DateTime.utc(2026, 12, 12);
    late TestChatStack stack;
    late LocalNotifications service;
    late MacNotifications center;
    late Map<int, Map<Object?, Object?>> posted;
    late List<String> opened;
    late bool sheet;
    late int permissionRequests;
    late List<Object?> deliveries;
    late Completer<bool>? permission;
    late Completer<void>? posting;

    setUp(() async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      stack = await TestChatStack.open();
      posted = {};
      opened = [];
      sheet = false;
      permissionRequests = 0;
      deliveries = [];
      permission = null;
      posting = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'initialize':
            final settings = call.arguments! as Map<Object?, Object?>;
            if (settings['requestAlertPermission'] == true ||
                settings['requestSoundPermission'] == true ||
                settings['requestBadgePermission'] == true) {
              permissionRequests++;
            }
            return true;
          case 'requestPermissions':
            permissionRequests++;
            return await permission?.future ?? true;
          case 'checkPermissions':
            return {'isEnabled': true};
          case 'show':
            final args = call.arguments! as Map<Object?, Object?>;
            deliveries.add(args['body']);
            await posting?.future;
            posted[args['id']! as int] = args;
          case 'cancel':
            posted.remove(call.arguments);
          case 'cancelAll':
            posted.clear();
          case 'getActiveNotifications':
            return posted.values.toList();
          case 'getNotificationAppLaunchDetails':
            return {'notificationLaunchedApp': false};
          default:
            fail('Unexpected notification action: ${call.method}');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    Future<void> start({bool allow = true}) async {
      center = MacNotifications(SharedPreferencesAsync());
      await center.initialize();
      service = LocalNotifications(
        center: center,
        chat: stack.service,
        sha256: CryptographySha256Digest(),
        sheetFocused: () => sheet,
        openWindow: () async => opened.add('window'),
      );
      addTearDown(service.dispose);
      await service.restore(gateway);
      if (allow) await service.allow(gateway);
      service
        ..setForeground(active: false)
        ..attach(gateway, opened.add);
    }

    Future<void> launch(WidgetTester tester, {bool allow = true}) async {
      await start(allow: allow);
      await tester.runAsync(() => stack.service.connect(testGatewayTarget()));
      await settleLiveStreams(tester);
    }

    Future<void> elapse(WidgetTester tester, [int seconds = 3]) async {
      await tester.pump(Duration(seconds: seconds));
      await settleLiveStreams(tester);
    }

    void reply(int id) => stack.gatewayClient.emitEvent(
      ChatIncomingMessageEvent(
        IncomingChatMessage(
          conversationId: 'trip',
          serverMessageId: id,
          role: ChatMessageRole.assistant,
          content: 'Tokyo $id',
          createdAt: now,
        ),
        eventId: 'reply-$id',
      ),
    );

    void prompt(String id, ChatPromptContent content) =>
        stack.gatewayClient.emitEvent(
          ChatPromptEvent(
            ChatActivePrompt(
              promptId: id,
              conversationId: 'trip',
              timestamp: now,
              content: content,
            ),
            eventId: 'waiting-$id',
          ),
        );

    Future<void> tap(Object? payload) async {
      final call = MethodCall('didReceiveNotificationResponse', {
        'notificationResponseType': 0,
        'payload': payload,
      });
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(call),
        null,
      );
    }

    testWidgets('should stay off until allowed, without asking the system', (
      tester,
    ) async {
      await launch(tester, allow: false);
      reply(1);
      await settleLiveStreams(tester);
      await elapse(tester);
      expect(permissionRequests, 0);
      expect(posted, isEmpty);
    });

    testWidgets(
      'should let an already paired Mac opt in later and turn alerts off',
      (tester) async {
        await launch(tester, allow: false);
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.light(),
            home: Scaffold(
              body: NotificationSwitch(
                gateway: gateway,
                setting: (
                  service: service,
                  onAllowed: () => service.attach(gateway, opened.add),
                ),
              ),
            ),
          ),
        );
        final toggle = find.text('Allow notifications');
        await tester.tap(toggle);
        await settleLiveStreams(tester);
        expect(permissionRequests, 1);
        reply(1);
        await settleLiveStreams(tester);
        await elapse(tester);
        expect(deliveries, ['Tokyo 1']);
        await tester.tap(toggle);
        await settleLiveStreams(tester);
        expect(await center.consent(), isNull);
        expect(posted, isEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets('should skip a failure after the app came to the front', (
      tester,
    ) async {
      await launch(tester);
      const failure = ChatTurnEvent(
        conversationId: 'train',
        status: ChatTurnStatus.failed,
        eventId: 'not-sent',
        error: 'The train has left',
      );
      stack.gatewayClient.emitEvent(failure);
      await settleLiveStreams(tester);
      service.setForeground(active: true);
      await elapse(tester);
      expect(deliveries, isEmpty);
    });

    testWidgets('should include the reason for a failed task', (tester) async {
      await launch(tester);
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'train',
          status: ChatTurnStatus.failed,
          eventId: 'not-sent',
          error: 'The train has left',
        ),
      );
      await settleLiveStreams(tester);
      await elapse(tester);
      expect(deliveries, ['The train has left']);
    });

    testWidgets(
      'should wait three seconds, open on click and withdraw on read',
      (tester) async {
        await launch(tester);
        reply(1);
        await settleLiveStreams(tester);
        await elapse(tester, 2);
        expect(posted, isEmpty);
        await elapse(tester, 1);
        final message = posted.values.single;
        expect(message['body'], 'Tokyo 1');
        await tap(message['payload']);
        await tester.pump();
        expect(opened, ['window', 'trip']);
        stack.gatewayClient.emitEvent(
          const ChatConversationReadEvent(conversationId: 'trip', throughId: 1),
        );
        await settleLiveStreams(tester);
        expect(posted, isEmpty);
      },
    );

    testWidgets('should not show what was read elsewhere during the wait', (
      tester,
    ) async {
      await launch(tester);
      reply(1);
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(
        const ChatConversationReadEvent(conversationId: 'trip', throughId: 1),
      );
      await settleLiveStreams(tester);
      await elapse(tester);
      expect(posted, isEmpty);
    });

    testWidgets('should skip a question already seen on the phone', (
      tester,
    ) async {
      await launch(tester);
      prompt('which', ChatQuestionPrompt(question: 'Which train?'));
      await settleLiveStreams(tester);
      expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
      stack.gatewayClient.emitEvent(const ChatNoticeSeenEvent('waiting-which'));
      await settleLiveStreams(tester);
      await elapse(tester);
      expect(deliveries, isEmpty);
    });

    testWidgets('should remind about the oldest question seen in front', (
      tester,
    ) async {
      await launch(tester);
      service.setForeground(active: true);
      prompt('which', ChatQuestionPrompt(question: 'Which train?'));
      await settleLiveStreams(tester);
      service.setForeground(active: false);
      prompt('approve', ChatApprovalPrompt(command: 'book', actions: const []));
      await settleLiveStreams(tester);
      await elapse(tester);
      expect(deliveries, ['Which train?']);
      stack.gatewayClient.emitEvent(const ChatPromptClosedEvent('which'));
      await settleLiveStreams(tester);
      expect(deliveries, ['Which train?', 'book']);
    });

    testWidgets('should not repeat what the phone saw during Live', (
      tester,
    ) async {
      await launch(tester);
      stack.service.setVisibility(
        const VisibleChats(
          conversationIds: {'trip'},
          previews: {},
          tellingConversationId: 'trip',
        ),
      );
      prompt('which', ChatQuestionPrompt(question: 'Which train?'));
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(const ChatNoticeSeenEvent('waiting-which'));
      await settleLiveStreams(tester);
      await stack.service.leaveUnread('waiting-which');
      await elapse(tester);
      expect(deliveries, isEmpty);
    });

    testWidgets('should withdraw even if an answer beats delivery', (
      tester,
    ) async {
      await launch(tester);
      posting = Completer<void>();
      prompt('which', ChatQuestionPrompt(question: 'Which train?'));
      await settleLiveStreams(tester);
      await elapse(tester);
      stack.gatewayClient.emitEvent(const ChatPromptClosedEvent('which'));
      await settleLiveStreams(tester);
      posting!.complete();
      await settleLiveStreams(tester);
      expect(deliveries, ['Which train?']);
      expect(posted, isEmpty);
    });

    testWidgets(
      'should keep the oldest prompt until answered, even across restarts',
      (tester) async {
        await launch(tester);
        prompt('which', ChatQuestionPrompt(question: 'Which train?'));
        prompt(
          'approve:2',
          ChatApprovalPrompt(
            command: 'book',
            reason: 'Spends money',
            actions: const [],
          ),
        );
        await settleLiveStreams(tester);
        await elapse(tester);
        expect(deliveries, ['Which train?']);
        stack.gatewayClient.emitEvent(const ChatPromptClosedEvent('which'));
        await settleLiveStreams(tester);
        expect(posted.values.single['title'], startsWith('Approval needed · '));
        expect(
          posted.values.single['body'],
          'book\nWhy it was flagged: Spends money',
        );
        service.dispose();
        await start(allow: false);
        await settleLiveStreams(tester);
        expect(
          posted.values.single['body'],
          'book\nWhy it was flagged: Spends money',
        );
        stack.gatewayClient.emitEvent(const ChatPromptClosedEvent('approve:2'));
        await settleLiveStreams(tester);
        expect(posted, isEmpty);
      },
    );

    testWidgets('should keep a newer Inbox card through an old read', (
      tester,
    ) async {
      await launch(tester);
      stack.gatewayClient.emitEvent(
        ChatInboxEvent(
          card: InboxCard(
            cardId: 8,
            title: 'Rail',
            content: 'Ready',
            createdAt: now,
            isRead: false,
            conversationId: null,
          ),
          eventId: 'inbox-8',
        ),
      );
      await settleLiveStreams(tester);
      await elapse(tester);
      await tester.runAsync(() => stack.service.markInboxRead(7));
      await settleLiveStreams(tester);
      expect(posted.values.single['title'], 'Rail');
      await tester.runAsync(() => stack.service.markInboxRead(8));
      await settleLiveStreams(tester);
      expect(posted, isEmpty);
    });

    testWidgets(
      'should skip the sheet, the main window and what Live has told',
      (tester) async {
        await launch(tester);
        sheet = true;
        reply(1);
        await settleLiveStreams(tester);
        sheet = false;
        service.setForeground(active: true);
        reply(2);
        await settleLiveStreams(tester);
        service.setForeground(active: false);
        stack.service.setVisibility(
          const VisibleChats(
            conversationIds: {'trip'},
            previews: {},
            tellingConversationId: 'trip',
          ),
        );
        reply(3);
        await settleLiveStreams(tester);
        await stack.service.acknowledgeTold('reply-3');
        await elapse(tester);
        expect(posted, isEmpty);
        reply(4);
        await settleLiveStreams(tester);
        await stack.service.leaveUnread('reply-4');
        await elapse(tester);
        expect(posted.values.single['body'], 'Tokyo 4');
      },
    );

    testWidgets('should forget pending deliveries and taps when unpaired', (
      tester,
    ) async {
      await launch(tester);
      reply(1);
      await settleLiveStreams(tester);
      await elapse(tester);
      final payload = posted.values.single['payload'];
      reply(2);
      await settleLiveStreams(tester);
      await service.forget(gateway);
      await tap(payload);
      await elapse(tester);
      expect(posted, isEmpty);
      expect(opened, isEmpty);
      expect(await center.consent(), isNull);
    });

    testWidgets('should ignore a permission answer after unpairing', (
      tester,
    ) async {
      await launch(tester, allow: false);
      permission = Completer<bool>();
      final allowed = service.allow(gateway);
      await service.forget(gateway);
      permission!.complete(true);
      expect(await allowed, isFalse);
      expect(await center.consent(), isNull);
    });
  });
}
