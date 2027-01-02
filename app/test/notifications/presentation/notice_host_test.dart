import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/presentation/in_app_banner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

void main() {
  group('Foreground notifications', () {
    setUp(usePhoneSize);
    late TestChatStack stack;
    final now = DateTime.utc(2026, 12, 12);
    final banner = find.byType(InAppBanner);

    Future<void> launch(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      stack = await TestChatStack.open();
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
    }

    ChatIncomingMessageEvent reply(int id, {bool live = true}) =>
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'trip',
            serverMessageId: id,
            role: ChatMessageRole.assistant,
            content: '東京 · café $id',
            createdAt: now,
          ),
          eventId: live ? 'reply-$id' : null,
        );

    testWidgets('should only report reads until a route covers the thread', (
      tester,
    ) async {
      await launch(tester);
      stack.controller.openConversation('trip');
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(reply(1));
      await settleLiveStreams(tester);
      expect(banner, findsNothing);
      expect(
        (await stack.conversations.findById('trip'))?.lastReadMessageId,
        1,
      );
      await tester.tap(find.byTooltip('Conversations'));
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(reply(2));
      await settleLiveStreams(tester);
      expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
      expect(stack.gatewayClient.conversationReads, [
        (conversationId: 'trip', throughId: 1),
      ]);
      expect(stack.controller.isConversationUnread('trip'), isTrue);
      expect(
        (await stack.conversations.findById('trip'))?.lastReadMessageId,
        1,
      );
      expect(banner, findsOneWidget);
      await tester.tap(banner);
      await settleLiveStreams(tester);
      expect(find.byType(ConversationsScreen), findsNothing);
      expect(banner, findsNothing);
      expect(stack.controller.isConversationUnread('trip'), isFalse);
      expect(
        (await stack.conversations.findById('trip'))?.lastReadMessageId,
        2,
      );
    });

    testWidgets(
      'should leave a reply unread while its window is closed or behind '
      'another one',
      (tester) async {
        final window = ValueNotifier<AppWindowState?>((
          isVisible: true,
          hasFocus: false,
        ));
        addTearDown(window.dispose);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        stack = await TestChatStack.open();
        await tester.pumpWidget(
          WindowStateScope(state: window, child: buildChatShell(stack)),
        );
        await settleLiveStreams(tester);
        stack.controller.openConversation('trip');
        await settleLiveStreams(tester);
        stack.gatewayClient.emitEvent(reply(1));
        await settleLiveStreams(tester);
        expect(stack.controller.isConversationUnread('trip'), isTrue);

        window.value = (isVisible: false, hasFocus: false);
        stack.gatewayClient.emitEvent(reply(2));
        await settleLiveStreams(tester);
        expect(stack.controller.isConversationUnread('trip'), isTrue);
        expect(stack.gatewayClient.conversationReads, isEmpty);

        window.value = (isVisible: true, hasFocus: true);
        await settleLiveStreams(tester);
        expect(stack.controller.isConversationUnread('trip'), isFalse);
        expect(stack.gatewayClient.conversationReads, [
          (conversationId: 'trip', throughId: 2),
        ]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'should never acknowledge background events or replay them on resume',
      (tester) async {
        await launch(tester);
        stack.gatewayClient.emitEvent(reply(1, live: false));
        await settleLiveStreams(tester);
        expect(banner, findsNothing);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        stack.gatewayClient.emitEvent(reply(2));
        await settleLiveStreams(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
        expect(banner, findsNothing);
        expect(stack.controller.isConversationUnread('trip'), isTrue);
        stack.gatewayClient.emitEvent(reply(3));
        await settleLiveStreams(tester);
        expect(banner, findsOneWidget);
        await tester.pump(const Duration(seconds: 10));
        expect(banner, findsNothing);
        expect(stack.controller.isConversationUnread('trip'), isTrue);
        expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
        expect(stack.gatewayClient.conversationReads, isEmpty);
      },
    );

    testWidgets(
      'should check desktop focus when streaming finishes and read on return',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        await launch(tester);
        stack.controller.openConversation('trip');
        await settleLiveStreams(tester);
        stack.gatewayClient.emitEvent(
          const ChatDeltaEvent(conversationId: 'trip', delta: '東京'),
        );
        await settleLiveStreams(tester, settleAnimations: false);
        expect(stack.gatewayClient.conversationReads, isEmpty);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        stack.gatewayClient.emitEvent(reply(4));
        await settleLiveStreams(tester);
        expect(stack.controller.isConversationUnread('trip'), isTrue);
        expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
        expect(stack.gatewayClient.conversationReads, isEmpty);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settleLiveStreams(tester);
        expect(stack.controller.isConversationUnread('trip'), isFalse);
        expect(stack.gatewayClient.conversationReads, [
          (conversationId: 'trip', throughId: 4),
        ]);
        stack.gatewayClient.emitEvent(reply(5));
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.conversationReads.last, (
          conversationId: 'trip',
          throughId: 5,
        ));
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }),
    );

    testWidgets(
      'should leave new replies unread until scrolling back to the bottom',
      (tester) async {
        await launch(tester);
        stack.controller.openConversation('trip');
        await settleLiveStreams(tester);
        await tester.runAsync(
          () => stack.localStore.recordHistoryBatch([
            for (var i = 1; i <= 40; i++) reply(i, live: false).message,
          ]),
        );
        await settleLiveStreams(tester);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 650));
        await tester.pumpAndSettle();
        stack.gatewayClient.emitEvent(reply(41));
        await settleLiveStreams(tester);
        expect(stack.controller.isConversationUnread('trip'), isTrue);
        expect(stack.gatewayClient.conversationReads.last.throughId, 40);
        expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
        await tester.tap(find.byTooltip('Jump to bottom'));
        await settleLiveStreams(tester);
        expect(stack.controller.isConversationUnread('trip'), isFalse);
        expect(stack.gatewayClient.conversationReads.last.throughId, 41);
      },
    );

    testWidgets(
      'should clear the banner and dot when another device reads a reply',
      (tester) async {
        await launch(tester);
        stack.controller.openConversation('elsewhere');
        await settleLiveStreams(tester);
        stack.gatewayClient.emitEvent(reply(9));
        await settleLiveStreams(tester);
        expect(banner, findsOneWidget);
        expect(stack.controller.isConversationUnread('trip'), isTrue);
        stack.gatewayClient.emitEvent(
          const ChatConversationReadEvent(conversationId: 'trip', throughId: 9),
        );
        await settleLiveStreams(tester);
        expect(banner, findsNothing);
        expect(stack.controller.isConversationUnread('trip'), isFalse);
        expect(stack.gatewayClient.conversationReads, isEmpty);
        expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
      },
    );

    testWidgets(
      'should clear a desktop failure dot only after a later reply is read',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 800);
        await launch(tester);
        stack.controller.openConversation('elsewhere');
        stack.gatewayClient
          ..emitEvent(reply(7))
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'trip',
              status: ChatTurnStatus.failed,
              eventId: 'failure',
            ),
          )
          ..emitEvent(
            const ChatConversationReadEvent(
              conversationId: 'trip',
              throughId: 7,
            ),
          );
        await settleLiveStreams(tester);
        final row = find.byKey(const ValueKey('conversation-row-trip'));
        final unread = find.descendant(
          of: row,
          matching: find.byIcon(Icons.circle),
        );
        expect(row, findsOneWidget);
        expect(unread, findsOneWidget);
        expect(find.text('Something went wrong'), findsOneWidget);

        stack.gatewayClient
          ..emitEvent(reply(9))
          ..emitEvent(
            const ChatConversationReadEvent(
              conversationId: 'trip',
              throughId: 9,
            ),
          );
        await settleLiveStreams(tester);
        expect(row, findsOneWidget);
        expect(unread, findsNothing);
        expect(banner, findsNothing);
        expect(stack.gatewayClient.conversationReads, isEmpty);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }),
    );

    testWidgets('should clear the waiting alert when another device answers', (
      tester,
    ) async {
      await launch(tester);
      stack.gatewayClient.emitEvent(
        ChatPromptEvent(
          ChatActivePrompt(
            conversationId: 'trip',
            promptId: 'clarify:q',
            timestamp: now,
            content: ChatQuestionPrompt(question: 'Which city?'),
          ),
          eventId: 'waiting',
        ),
      );
      await settleLiveStreams(tester);
      expect(stack.controller.isConversationUnread('trip'), isTrue);
      expect(find.text('Waiting for your answer'), findsOneWidget);
      stack.gatewayClient.emitEvent(const ChatPromptClosedEvent('clarify:q'));
      await settleLiveStreams(tester);
      expect(banner, findsNothing);
      expect(stack.controller.isConversationUnread('trip'), isFalse);
      expect(stack.gatewayClient.acknowledgedEventIds, ['waiting']);
    });

    testWidgets('should keep the alert of a later approval until that one is '
        'answered', (tester) async {
      await launch(tester);
      ChatActivePrompt approval(String id) => ChatActivePrompt(
        conversationId: 'trip',
        promptId: id,
        timestamp: now,
        content: ChatApprovalPrompt(command: 'rm x', actions: const []),
      );
      Future<void> close(String id) async {
        stack.gatewayClient.emitEvent(ChatPromptClosedEvent(id));
        await settleLiveStreams(tester);
      }

      stack.gatewayClient.emitEvent(
        ChatPromptEvent(approval('approval:1'), eventId: 'first'),
      );
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(
        ChatPromptEvent(approval('approval:2'), eventId: 'second'),
      );
      await settleLiveStreams(tester);

      await close('approval:1');
      expect(find.text('Waiting for your OK'), findsOneWidget);
      expect(stack.controller.isConversationUnread('trip'), isTrue);

      await close('approval:2');
      expect(banner, findsNothing);
      expect(stack.controller.isConversationUnread('trip'), isFalse);
    });

    testWidgets('should replace a failure banner and open the new Inbox card', (
      tester,
    ) async {
      await launch(tester);
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'trip',
          status: ChatTurnStatus.failed,
          eventId: 'failure',
        ),
      );
      await settleLiveStreams(tester);
      expect(find.text('Something went wrong'), findsOneWidget);
      stack.gatewayClient.emitEvent(
        ChatInboxEvent(
          card: InboxCard(
            cardId: 1,
            title: null,
            content: 'Invoice ready',
            createdAt: now,
            isRead: false,
            conversationId: null,
          ),
          eventId: 'card',
        ),
      );
      await settleLiveStreams(tester);
      expect(find.text('Something went wrong'), findsNothing);
      expect(stack.gatewayClient.acknowledgedEventIds, ['failure', 'card']);
      await tester.tap(banner);
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isTrue);
      expect(banner, findsNothing);
    });
  });
}
