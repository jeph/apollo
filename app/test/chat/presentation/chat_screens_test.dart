import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

Future<TestChatStack> _openStack(
  WidgetTester tester, {
  required int historyPageSize,
  ChatException? connectError,
}) async {
  final stack = await tester.runAsync(
    () => TestChatStack.open(
      historyPageSize: historyPageSize,
      connectError: connectError,
    ),
  );
  return stack!;
}

Future<void> _cacheThread(
  WidgetTester tester,
  TestChatStack stack,
  String conversationId, {
  required int messageCount,
}) async {
  final start = DateTime(2026, 12, 10, 18);
  await tester.runAsync(
    () => stack.localStore.recordHistoryBatch([
      for (var id = 1; id <= messageCount; id++)
        IncomingChatMessage(
          conversationId: conversationId,
          serverMessageId: id,
          role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
          content: 'Message #$id — line 1\nSecond line of content for height.',
          createdAt: start.add(Duration(minutes: id)),
        ),
    ]),
  );
}

ScrollPosition _historyPosition(WidgetTester tester) => tester
    .widget<CustomScrollView>(find.byType(CustomScrollView))
    .controller!
    .position;

Future<void> _scrollTowardsOlder(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
  await tester.pump();
}

const _relayOffline = ChatGatewayUnavailableException(
  'failed to connect to relay',
  reason: ChatUnreachableReason.relay,
);

void main() {
  group('New Conversation and Conversation screens', () {
    setUp(usePhoneSize);
    late TestChatStack stack;

    setUp(() async {
      stack = await TestChatStack.open(
        initialTime: DateTime(2026, 12, 10, 19, 26),
      );
    });

    testWidgets('should never warn for a one-second disconnect', (
      tester,
    ) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Connecting…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Hermes is out of reach'), findsNothing);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Connecting…'), findsOneWidget);
      expect(stack.delayScheduler.fireNext(), isTrue);
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Connecting…'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Hermes is out of reach'), findsNothing);
    });

    testWidgets(
      'should float connection notices without moving the new chat screen',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);
        final greeting = find.text('Good evening');
        final greetingRect = tester.getRect(greeting);
        final composerRect = tester.getRect(find.byType(ChatComposer));

        stack.gatewayClient.emitConnectionState(
          ChatGatewayConnectionState.disconnected,
        );
        await settleLiveStreams(tester, settleAnimations: false);

        expect(find.text('Connecting…'), findsOneWidget);
        expect(tester.getRect(greeting), greetingRect);
        expect(tester.getRect(find.byType(ChatComposer)), composerRect);

        await tester.pump(const Duration(seconds: 5));

        expect(find.text('Hermes is out of reach'), findsOneWidget);
        expect(tester.getRect(greeting), greetingRect);
        expect(tester.getRect(find.byType(ChatComposer)), composerRect);
      },
    );

    testWidgets(
      'should float connection notices over a thread and let it scroll '
      'underneath',
      (tester) async {
        await _cacheThread(tester, stack, 'conv-long', messageCount: 24);
        stack.gatewayClient
          ..syncedConversations = [
            Conversation(
              id: 'conv-long',
              title: 'Long thread',
              latestMessageId: 24,
              updatedAt: DateTime(2026, 12, 10, 18, 24),
            ),
          ]
          ..onFetchHistory = (request) async => ChatHistoryPage(
            unchanged: true,
            hasMore: false,
            messages: const [],
          );
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);
        stack.controller.openConversation('conv-long');
        await settleLiveStreams(tester);
        final newest = find.textContaining('Message #24', findRichText: true);
        final threadRect = tester.getRect(find.byType(CustomScrollView));
        final newestRect = tester.getRect(newest.first);

        stack.gatewayClient.emitConnectionState(
          ChatGatewayConnectionState.disconnected,
        );
        await settleLiveStreams(tester, settleAnimations: false);

        final notice = find.text('Connecting…');
        expect(threadRect.contains(tester.getCenter(notice)), isTrue);
        expect(tester.getRect(find.byType(CustomScrollView)), threadRect);
        expect(tester.getRect(newest.first), newestRect);

        await tester.dragFrom(tester.getCenter(notice), const Offset(0, 200));
        await tester.pump();

        expect(_historyPosition(tester).extentBefore, greaterThan(0));
      },
    );

    testWidgets(
      'should count a slow first connection and retries as one outage',
      (tester) async {
        final attempt = Completer<void>();
        stack.gatewayClient
          ..pendingConnect = attempt
          ..connectError = const ChatGatewayUnavailableException(
            'relay offline',
            reason: ChatUnreachableReason.relay,
          );
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester, settleAnimations: false);
        expect(find.text('Connecting…'), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        attempt.complete();
        await settleLiveStreams(tester, settleAnimations: false);
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester, settleAnimations: false);
        expect(find.text('Connecting…'), findsOneWidget);
        expect(find.text("Can't reach the relay"), findsNothing);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text("Can't reach the relay"), findsOneWidget);
        expect(find.text('Connecting…'), findsNothing);
      },
    );

    testWidgets(
      'should retry on resume without waiting for a background timer',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        stack.gatewayClient.connectError =
            const ChatGatewayUnavailableException('offline');
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
        stack.gatewayClient.connectError = null;
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await settleLiveStreams(tester);
        expect(stack.controller.connectionSnapshot.isConnected, isTrue);
        expect(stack.gatewayClient.connectedTargets, hasLength(2));
        expect(stack.delayScheduler.pending, isEmpty);
      },
    );

    testWidgets(
      'should open a card, seed its reply and return to the same thread',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final card = InboxCard(
          cardId: 42,
          title: 'Backup check',
          content: 'NAS unreachable',
          createdAt: stack.clock.now(),
          isRead: false,
          conversationId: null,
        );
        stack.gatewayClient.syncedInbox = [card];
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        Future<void> openInbox() async {
          await tester.tap(find.byTooltip('Conversations'));
          await settleLiveStreams(tester);
          await tester.tap(find.byKey(const ValueKey<String>('inbox-row')));
          await settleLiveStreams(tester);
        }

        await openInbox();
        expect(find.byType(TextField), findsNothing);
        expect(stack.gatewayClient.readInboxThroughIds, [42]);
        final action = find.byKey(const ValueKey<String>('inbox-open-42'));
        final seed = find.byKey(const ValueKey<String>('inbox-thread-seed'));
        await tester.tap(action);
        await settleLiveStreams(tester);
        expect(seed, findsOneWidget);
        expect(stack.controller.activeConversationId, isNull);
        expect(stack.controller.conversations, isEmpty);
        await tester.enterText(find.byType(TextField), 'Can you retry?');
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);
        final sent = stack.gatewayClient.sentMessages.single;
        expect(sent.inboxCardId, 42);
        expect(sent.text, 'Can you retry?');
        expect(seed, findsOneWidget);
        await openInbox();
        expect(find.text('Continue thread'), findsOneWidget);
        await tester.tap(action);
        await settleLiveStreams(tester);
        expect(stack.controller.activeConversationId, sent.conversationId);
        expect(seed, findsOneWidget);
        expect(stack.gatewayClient.sentMessages, [sent]);
      },
    );

    testWidgets(
      'should create conversation from New Conversation, show live Drift '
      'updates, render Markdown replies, and reopen from recent list',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        expect(find.text('Thursday Dec 10'), findsOneWidget);
        expect(find.text('Good evening'), findsOneWidget);
        expect(find.text('Ask anything'), findsOneWidget);
        expect(find.text('Pick up where you left off'), findsNothing);

        await tester.enterText(
          find.byType(TextField),
          'Find a table for four on Saturday 🍝',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);

        expect(stack.controller.activeConversationId, equals('conv-1'));
        expect(find.text('Thursday Dec 10'), findsOneWidget);
        expect(
          find.text('Find a table for four on Saturday 🍝'),
          findsNWidgets(2),
        );
        expect(find.text('Ask a follow-up'), findsOneWidget);

        stack.gatewayClient.emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            clientMessageId: 'msg-1',
          ),
        );
        await settleLiveStreams(tester, settleAnimations: false);
        expect(find.text('Thinking'), findsOneWidget);

        stack.gatewayClient
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 1,
                clientMessageId: 'msg-1',
                role: ChatMessageRole.user,
                content: 'Find a table for four on Saturday 🍝',
                createdAt: stack.clock.now(),
              ),
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 2,
                role: ChatMessageRole.assistant,
                content:
                    'Here is a **quick script** and options:\n\n'
                    '```dart\nfinal seats = 4;\n```\n',
                createdAt: stack.clock.now().add(const Duration(seconds: 2)),
              ),
            ),
          )
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.finished,
              clientMessageId: 'msg-1',
            ),
          );
        await settleLiveStreams(tester);

        expect(find.text('Thinking'), findsNothing);
        expect(
          find.text('Find a table for four on Saturday 🍝'),
          findsOneWidget,
        );
        expect(find.text('dart'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);

        await stack.conversations.updateTitle(
          'conv-1',
          title: 'Dinner on Saturday',
        );
        await settleLiveStreams(tester);
        expect(find.text('Dinner on Saturday'), findsOneWidget);
        expect(
          find.text('Find a table for four on Saturday 🍝'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('New conversation'));
        await settleLiveStreams(tester);

        expect(find.text('Pick up where you left off'), findsOneWidget);
        expect(find.text('Dinner on Saturday'), findsOneWidget);

        await tester.tap(find.text('Dinner on Saturday'));
        await settleLiveStreams(tester);

        expect(stack.controller.activeConversationId, equals('conv-1'));
        expect(find.text('dart'), findsOneWidget);
      },
    );

    testWidgets('should send a follow-up only once on two taps', (
      tester,
    ) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.controller.openConversation('travel');
      await settleLiveStreams(tester);
      final input = find.byType(TextField);
      const question = "What's the weather this week?";
      await tester.enterText(input, question);
      await tester.pump();
      final send = tester.getCenter(find.byTooltip('Send message'));

      await tester.tapAt(send);
      await tester.tapAt(send);
      await settleLiveStreams(tester);

      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.byTooltip('Send message'), findsNothing);
      expect(stack.gatewayClient.sentMessages, const [
        RecordedChatSend(
          conversationId: 'travel',
          clientMessageId: 'msg-1',
          text: question,
        ),
      ]);
    });

    Widget composer(SubmitChatMessage submit) => MaterialApp(
      theme: ApolloTheme.dark(),
      home: Scaffold(
        body: ChatDraftScope(
          page: stack.controller.page,
          child: ChatComposer(onSubmit: submit),
        ),
      ),
    );

    testWidgets('should discard a late keyboard commit of the pending draft', (
      tester,
    ) async {
      final write = Completer<bool>();
      final sent = <String>[];
      await tester.pumpWidget(
        composer((text, {required attachments}) {
          sent.add(text);
          return write.future;
        }),
      );
      final input = find.byType(TextField);
      await tester.enterText(input, 'Weather in 東京?');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);

      await tester.enterText(input, 'Weather in 東京? ');
      write.complete(true);
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.byTooltip('Send message'), findsNothing);
      expect(sent, ['Weather in 東京?']);
    });

    testWidgets(
      'should keep the next draft when the composer reopens mid-send',
      (tester) async {
        final write = Completer<bool>();
        final input = find.byType(TextField);
        final screen = composer((_, {required attachments}) => write.future);
        await tester.pumpWidget(screen);
        await tester.enterText(input, 'First question');
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(screen);
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);

        await tester.enterText(input, 'And tomorrow?');
        write.complete(true);
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextField>(input).controller!.text,
          'And tomorrow?',
        );
      },
    );

    testWidgets('should restore the draft if the local write fails', (
      tester,
    ) async {
      await tester.pumpWidget(
        composer(
          (_, {required attachments}) async => throw Exception('Disk full'),
        ),
      );
      final input = find.byType(TextField);
      const draft = TextEditingValue(
        text: 'Save this\nfor later',
        selection: TextSelection.collapsed(offset: 9),
      );
      await tester.showKeyboard(input);
      tester.testTextInput.updateEditingValue(draft);
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).controller!.value, draft);
      expect(find.textContaining('Couldn’t queue'), findsOneWidget);
      expect(find.byTooltip('Send message'), findsOneWidget);
    });

    testWidgets('should show Queued outbox status when gateway is offline', (
      tester,
    ) async {
      stack.gatewayClient.sendError = const ChatGatewayUnavailableException(
        'offline',
      );

      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);

      await tester.enterText(find.byType(TextField), 'Queued offline note');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester);

      expect(find.text('Queued offline note'), findsNWidgets(2));
      expect(find.text('Sends when Hermes is back'), findsOneWidget);
    });

    testWidgets(
      'should show validation error when outgoing message exceeds UTF-8 limit',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        final oversized = 'a' * (maxOutgoingMessageTextBytes + 1);
        final accepted = await stack.controller.submitMessage(oversized);
        await settleLiveStreams(tester);

        expect(accepted, isFalse);
        expect(
          find.textContaining('exceeds $maxOutgoingMessageTextBytes bytes'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'should swap Stop for Send and pass plain text during a live reply',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);
        stack.controller.openConversation('travel');
        stack.gatewayClient
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'travel',
              status: ChatTurnStatus.started,
            ),
          )
          ..emitEvent(
            const ChatDeltaEvent(
              conversationId: 'travel',
              delta: 'Checking trains',
            ),
          );
        await settleLiveStreams(tester);
        final field = find.byType(TextField);
        expect(find.byTooltip('Stop response'), findsOneWidget);
        await tester.enterText(field, 'Also check buses');
        await tester.pump();
        expect(find.byTooltip('Stop response'), findsNothing);
        expect(find.text('Steer'), findsNothing);
        expect(find.text('Queue'), findsNothing);
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);
        final sent = stack.gatewayClient.sentMessages.single;
        expect(
          (sent.conversationId, sent.text),
          ('travel', 'Also check buses'),
        );
        expect(find.text('Sending'), findsOneWidget);
        expect(find.text('Also check buses'), findsOneWidget);
        expect(
          find.widgetWithText(SelectableText, 'Also check buses'),
          findsNothing,
        );
        expect(
          (await stack.conversations.findById('travel'))?.latestMessagePreview,
          isNot('Also check buses'),
        );
        expect(find.text('Checking trains'), findsOneWidget);
        expect(find.byTooltip('Stop response'), findsOneWidget);
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      },
    );

    void pending(String id, String text, {bool queued = true}) {
      stack.gatewayClient.emitEvent(
        ChatPendingMessageEvent(
          PendingChatMessage(
            conversationId: 'travel',
            clientMessageId: id,
            text: text,
            isQueued: queued,
          ),
        ),
      );
    }

    Future<void> sendWhileWorking(WidgetTester tester, String text) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.controller.openConversation('travel');
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'travel',
          status: ChatTurnStatus.started,
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);
    }

    testWidgets('should show a sending message once when Hermes accepts it', (
      tester,
    ) async {
      final receipt = Completer<ChatSendReceipt>();
      stack.gatewayClient.onSendMessage = (_) => receipt.future;
      await sendWhileWorking(tester, 'Direct only');
      expect(find.text('Sending'), findsOneWidget);
      expect(find.text('Direct only'), findsOneWidget);
      expect(find.byTooltip('Edit queued message'), findsNothing);

      final id = stack.gatewayClient.sentMessages.single.clientMessageId;
      pending(id, 'Direct only', queued: false);
      await settleLiveStreams(tester, settleAnimations: false);

      expect(find.text('Sending'), findsNothing);
      expect(find.text('Steering'), findsOneWidget);
      expect(find.text('Direct only'), findsOneWidget);
      receipt.complete(ChatSendReceipt(deduplicated: false, pending: true));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Direct only'), findsOneWidget);
    });

    testWidgets('should list a message that waits for an earlier send', (
      tester,
    ) async {
      final receipt = Completer<ChatSendReceipt>();
      stack.gatewayClient.onSendMessage = (_) => receipt.future;
      await sendWhileWorking(tester, 'Check trains');
      await tester.enterText(find.byType(TextField), 'Then buses');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);

      expect(stack.gatewayClient.sentMessages, hasLength(1));
      expect(find.text('Sending'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Check trains')).dy,
        lessThan(tester.getTopLeft(find.text('Then buses')).dy),
      );
      receipt.complete(ChatSendReceipt(deduplicated: false));
      await settleLiveStreams(tester, settleAnimations: false);
    });

    testWidgets('should move a sending message into chat when the turn ends', (
      tester,
    ) async {
      final receipt = Completer<ChatSendReceipt>();
      stack.gatewayClient.onSendMessage = (_) => receipt.future;
      await sendWhileWorking(tester, 'Direct only');
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'travel',
          status: ChatTurnStatus.finished,
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);

      expect(find.text('Sending'), findsNothing);
      expect(find.text('Sending...'), findsOneWidget);
      expect(
        find.widgetWithText(SelectableText, 'Direct only'),
        findsOneWidget,
      );
      receipt.complete(ChatSendReceipt(deduplicated: false));
      await settleLiveStreams(tester, settleAnimations: false);
    });

    testWidgets('should move a refused message into chat to retry', (
      tester,
    ) async {
      stack.gatewayClient.onSendMessage = (_) async =>
          throw const ChatSendRejectedException('Refused');
      await sendWhileWorking(tester, 'Direct only');

      expect(find.text('Sending'), findsNothing);
      expect(find.text('Not sent'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(
        find.widgetWithText(SelectableText, 'Direct only'),
        findsOneWidget,
      );
    });

    testWidgets('should keep activity on each side of a confirmed steer', (
      tester,
    ) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.controller.openConversation('travel');
      final now = stack.clock.now();
      const search = ActivityStep(
        stepId: 'search',
        kind: ActivityStepKind.tool,
        status: ActivityStepStatus.completed,
        toolName: 'web_search',
      );
      const calendar = ActivityStep(
        stepId: 'calendar',
        kind: ActivityStepKind.tool,
        status: ActivityStepStatus.completed,
        toolName: 'calendar_check',
      );
      void message(
        String text, {
        String? id,
        int? serverId,
        List<ActivityStep>? steps,
      }) {
        stack.gatewayClient.emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'travel',
              role: id == null
                  ? ChatMessageRole.assistant
                  : ChatMessageRole.user,
              content: text,
              clientMessageId: id,
              serverMessageId: serverId,
              createdAt: now,
              steps: steps,
            ),
          ),
        );
      }

      message('Find flights', id: 'original', serverId: 1);
      stack.gatewayClient
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'travel',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(
          const ChatStepEvent(conversationId: 'travel', step: search),
        );
      pending('filter', 'Direct only', queued: false);
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Done · 1 step'), findsNothing);
      message('Direct only', id: 'filter', serverId: 2, steps: [search]);
      stack.gatewayClient.emitEvent(
        const ChatStepEvent(conversationId: 'travel', step: calendar),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(stack.controller.activeLiveActivitySteps?.value, [calendar]);
      expect(find.text('Steering'), findsNothing);
      final fold = find.text('Done · 1 step');
      final steer = find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == 'Direct only',
      );
      expect(
        tester.getTopLeft(find.text('Find flights')).dy,
        lessThan(tester.getTopLeft(fold).dy),
      );
      expect(tester.getTopLeft(fold).dy, lessThan(tester.getTopLeft(steer).dy));

      message('Booked', serverId: 3, steps: [calendar]);
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'travel',
          status: ChatTurnStatus.finished,
        ),
      );
      await settleLiveStreams(tester);
      final rows = await tester.runAsync(
        () => stack.messages.listByConversation('travel'),
      );
      expect(
        [for (final row in rows!) await stack.messages.listSteps(row.localId!)],
        [
          <ActivityStep>[],
          [search],
          [calendar],
        ],
      );
      expect(fold, findsNWidgets(2));
      final ordered = [fold.first, fold.last]
        ..sort(
          (a, b) => tester.getTopLeft(a).dy.compareTo(tester.getTopLeft(b).dy),
        );
      await tester.tap(ordered.first);
      await tester.pumpAndSettle();
      expect(find.text('Checked your calendar'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Searched the web')).dy,
        lessThan(tester.getTopLeft(steer).dy),
      );
      await tester.tap(ordered.last);
      await tester.pumpAndSettle();
      expect(find.text('Searched the web'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Checked your calendar')).dy,
        greaterThan(tester.getTopLeft(steer).dy),
      );
    });

    testWidgets('should show a Live call as it was said, without touching what '
        'Hermes is writing', (tester) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.controller.openConversation('travel');
      final now = stack.clock.now();
      const lines = <SpokenLine>[
        (isUser: true, isRequest: false, text: 'How are you?'),
        (isUser: false, isRequest: false, text: 'Great.'),
        (isUser: true, isRequest: true, text: 'Find a train.'),
        (isUser: false, isRequest: false, text: 'To Porto?'),
        (isUser: true, isRequest: true, text: 'Yes'),
      ];
      stack.gatewayClient
        ..emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'travel',
              role: ChatMessageRole.user,
              content: 'For Hermes',
              spokenLines: lines,
              createdAt: now,
              serverMessageId: 1,
            ),
          ),
        )
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'travel',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(
          const ChatDeltaEvent(conversationId: 'travel', delta: 'Two routes'),
        )
        ..emitEvent(
          const ChatSpokenLinesEvent(
            conversationId: 'travel',
            messageId: 1,
            lines: [...lines, (isUser: true, isRequest: false, text: 'Thanks')],
          ),
        );
      await settleLiveStreams(tester, settleAnimations: false);

      final shown = [
        for (final line in lines) line.text,
        'Thanks',
        'Two routes',
      ];
      final tops = [
        for (final text in shown)
          tester.getTopLeft(find.textContaining(text)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(find.widgetWithText(SelectableText, 'For Hermes'), findsNothing);
      expect(find.byIcon(Icons.graphic_eq_rounded), findsNWidgets(2));
    });

    testWidgets('should show a Live call without a request below the chat, and '
        "by the voice's last words in the list", (tester) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.controller.openConversation('mars');
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'mars',
            role: ChatMessageRole.user,
            content: '',
            spokenLines: const [
              (isUser: true, isRequest: false, text: 'How far is Mars?'),
              (isUser: false, isRequest: false, text: 'It depends.'),
              (isUser: true, isRequest: false, text: 'Thanks'),
            ],
            createdAt: stack.clock.now(),
            serverMessageId: 1,
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);

      final bubbles = tester.widgetList<SelectableText>(
        find.byType(SelectableText),
      );
      expect(
        [for (final bubble in bubbles) bubble.data],
        ['How far is Mars?', 'It depends.', 'Thanks'],
      );
      final chat = await tester.runAsync(
        () => stack.service.watchConversation('mars').first,
      );
      expect(chat?.latestMessagePreview, 'It depends.');
    });

    testWidgets('should move only the steers added to context into chat', (
      tester,
    ) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.controller.openConversation('travel');
      final now = stack.clock.now();
      stack.gatewayClient
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'travel',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(
          const ChatStepEvent(
            conversationId: 'travel',
            step: ActivityStep(
              stepId: 'route',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.running,
              toolName: 'search',
            ),
          ),
        );
      pending('filter', 'Direct only', queued: false);
      pending('time', 'After noon', queued: false);
      pending('again', 'Direct only', queued: false);
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Steering'), findsOneWidget);
      expect(find.text('Direct only'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Direct only').first).dy,
        lessThan(tester.getTopLeft(find.text('After noon')).dy),
      );
      expect(
        tester.getTopLeft(find.text('After noon')).dy,
        lessThan(tester.getTopLeft(find.text('Direct only').last).dy),
      );
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'travel',
            role: ChatMessageRole.assistant,
            content: 'Two routes',
            createdAt: now,
            serverMessageId: 1,
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Steering'), findsOneWidget);
      expect(find.text('Direct only'), findsNWidgets(2));
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'travel',
            role: ChatMessageRole.user,
            content: 'Direct only\nAfter noon',
            clientMessageId: 'filter',
            mergedClientMessageIds: const ['time'],
            steeringParts: const ['Direct only', 'After noon'],
            createdAt: now,
            serverMessageId: 2,
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Steering'), findsOneWidget);
      expect(
        stack.controller.activePendingMessages.single.clientMessageId,
        'again',
      );
      expect(
        tester.getTopLeft(find.text('Direct only').first).dy,
        lessThan(tester.getTopLeft(find.text('After noon')).dy),
      );
      expect(
        tester.getTopLeft(find.text('After noon')).dy,
        lessThan(tester.getTopLeft(find.text('Steering')).dy),
      );
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'travel',
            role: ChatMessageRole.user,
            content: 'Direct only',
            clientMessageId: 'again',
            createdAt: now,
            serverMessageId: 3,
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Steering'), findsNothing);
      final repeated = find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == 'Direct only',
      );
      expect(repeated, findsNWidgets(2));
      final positions = [
        tester.getTopLeft(repeated.first).dy,
        tester.getTopLeft(repeated.last).dy,
      ]..sort();
      final middle = tester.getTopLeft(find.text('After noon')).dy;
      expect(positions.first, lessThan(middle));
      expect(positions.last, greaterThan(middle));
    });

    testWidgets(
      'should bound pending previews and restore the entire queued draft',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);
        stack.controller.openConversation('travel');
        await settleLiveStreams(tester);
        final text = 'Check\n東京 ${'𝄞' * 500}\nLast line';
        pending('trains', text);
        pending('filter', 'Direct only', queued: false);
        await settleLiveStreams(tester);
        expect(find.text('Queued'), findsOneWidget);
        expect(find.text('Steering'), findsOneWidget);
        expect(find.text('Direct only'), findsOneWidget);
        final preview = find.textContaining('Check 東京');
        final line = tester.widget<Text>(preview).data!;
        expect(line, endsWith('…'));
        expect(line.length, lessThan(200));
        expect(line, endsWith('𝄞…'));
        final input = find.byType(TextField);
        expect(
          tester.getBottomLeft(preview).dy,
          lessThan(tester.getTopLeft(input).dy),
        );
        await tester.tap(find.byTooltip('Edit queued message'));
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.cancelledMessageIds, ['trains']);
        expect(find.text('Queued'), findsNothing);
        expect(find.text('Steering'), findsOneWidget);
        final field = tester.widget<TextField>(input);
        expect(field.controller!.text, text);
        expect(field.focusNode!.hasFocus, isTrue);
      },
    );

    testWidgets(
      'should restore an edit to the original chat after switching away',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);
        stack.controller.openConversation('travel');
        await settleLiveStreams(tester);
        pending('buses', 'Find buses');
        await settleLiveStreams(tester);
        final cancellation = Completer<bool>();
        stack.gatewayClient.pendingCancellation = cancellation;
        await tester.tap(find.byTooltip('Edit queued message'));
        await tester.pump();
        stack.controller.openConversation('work');
        await settleLiveStreams(tester, settleAnimations: false);
        cancellation.complete(true);
        await settleLiveStreams(tester);
        final input = find.byType(TextField);
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
        stack.controller.goBack();
        await settleLiveStreams(tester);
        expect(tester.widget<TextField>(input).controller!.text, 'Find buses');
        expect(find.byTooltip('Edit queued message'), findsNothing);
      },
    );

    testWidgets('should scroll pending messages independently of the input', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 480);
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      stack.controller.openConversation('travel');
      await settleLiveStreams(tester);
      for (var i = 0; i < 12; i++) {
        pending('trip-$i', 'Trip $i');
      }
      await settleLiveStreams(tester);
      final input = find.byType(TextField);
      final position = tester.getCenter(input);
      await tester.drag(find.text('Trip 0'), const Offset(0, -600));
      await settleLiveStreams(tester);
      expect(find.text('Trip 11').hitTestable(), findsOneWidget);
      expect(tester.getCenter(input), position);
      await tester.enterText(input, 'One more');
      await tester.pump();
      expect(find.byTooltip('Send message'), findsOneWidget);
    });

    testWidgets(
      'should protect drafts and leave refused edits out of the composer',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);
        stack.controller.openConversation('travel');
        await settleLiveStreams(tester);
        pending('buses', 'Find buses');
        await settleLiveStreams(tester);
        final input = find.byType(TextField);
        final edit = find.byTooltip('Edit queued message');
        await tester.enterText(input, 'My unsent draft');
        await tester.pump();
        await tester.tap(edit);
        await tester.pump();
        expect(stack.gatewayClient.cancelledMessageIds, isEmpty);
        expect(
          tester.widget<TextField>(input).controller!.text,
          'My unsent draft',
        );
        await tester.enterText(input, '');
        await tester.pump();
        stack.gatewayClient.cancelQueuedResult = false;
        await tester.tap(edit);
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.cancelledMessageIds, ['buses']);
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
        expect(find.text(stack.controller.composerError!), findsOneWidget);
      },
    );

    testWidgets(
      'should render streaming Markdown deltas incrementally, reconcile '
      'cleanly on final message, and show Stop while Hermes works',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        await tester.enterText(
          find.byType(TextField),
          'Explain streaming in Dart',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);

        expect(
          find.bySemanticsLabel('Hold to record a voice message'),
          findsOneWidget,
        );
        expect(find.byTooltip('Stop response'), findsNothing);

        final t0 = stack.clock.now();
        stack.gatewayClient.emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            clientMessageId: 'msg-1',
          ),
        );
        await settleLiveStreams(tester, settleAnimations: false);

        expect(find.text('Thinking'), findsOneWidget);
        expect(find.byTooltip('Stop response'), findsOneWidget);
        expect(find.byTooltip('Send message'), findsNothing);

        stack.gatewayClient.emitEvent(
          const ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Here is **live** streaming:\n\n```dart\nfinal n = ',
          ),
        );
        await settleLiveStreams(tester);

        expect(find.text('Thinking'), findsNothing);
        expect(find.byKey(const ValueKey<String>('streaming-reply')), findsOne);
        expect(find.text('dart'), findsOneWidget);

        stack.gatewayClient.emitEvent(
          const ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: '42;\n```\n\nDone 🚀',
          ),
        );
        await settleLiveStreams(tester);

        expect(find.textContaining('Done 🚀'), findsOneWidget);

        const finalContent =
            'Here is **live** streaming:\n\n```dart\nfinal n = 42;\n```\n\n'
            'Done 🚀';
        stack.gatewayClient
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 2,
                role: ChatMessageRole.assistant,
                content: finalContent,
                createdAt: t0.add(const Duration(milliseconds: 240)),
              ),
            ),
          )
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.finished,
              clientMessageId: 'msg-1',
            ),
          );
        await settleLiveStreams(tester);

        expect(
          find.byKey(const ValueKey<String>('streaming-reply')),
          findsNothing,
        );
        expect(find.byType(ApolloMarkdownBody), findsOneWidget);
        expect(find.text('dart'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ApolloMarkdownBody),
            matching: find.text('Done 🚀'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Hold to record a voice message'),
          findsOneWidget,
        );
        expect(find.byTooltip('Stop response'), findsNothing);
      },
    );

    testWidgets('should replace a live reply after a retry without replaying '
        'buffered text or rebuilding the composer on each chunk', (
      tester,
    ) async {
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
      await tester.enterText(find.byType(TextField), 'Explain this');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester);
      void send(String text, {bool reset = false}) {
        stack.gatewayClient.emitEvent(
          ChatDeltaEvent(conversationId: 'conv-1', delta: text, reset: reset),
        );
      }

      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'conv-1',
          status: ChatTurnStatus.started,
        ),
      );
      send('First attempt\n\nPartial reply');
      await settleLiveStreams(tester);
      expect(find.text('First attempt'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));

      send(' discarded');
      send('Café', reset: true);
      send(' 日本語');
      send(' 👩🏽‍💻');
      await settleLiveStreams(tester);
      expect(find.text('Café 日本語 👩🏽‍💻'), findsOneWidget);
      expect(find.textContaining('First attempt'), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)), same(field));

      send('  ', reset: true);
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Thinking'), findsOneWidget);
      expect(find.textContaining('Café'), findsNothing);
    });

    testWidgets(
      'should send stop RPC and restore the microphone when the turn stops',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        await tester.enterText(find.byType(TextField), 'Run long task');
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);

        stack.gatewayClient
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              clientMessageId: 'msg-1',
            ),
          )
          ..emitEvent(
            const ChatDeltaEvent(
              conversationId: 'conv-1',
              delta: 'Working on a long answer...',
            ),
          );
        await settleLiveStreams(tester);

        final stopCompleter = Completer<bool>();
        stack.gatewayClient.pendingStopCompleter = stopCompleter;

        await tester.tap(find.byTooltip('Stop response'));
        await tester.pump();
        expect(stack.gatewayClient.stopRequests, equals(['conv-1']));
        expect(stack.controller.isActiveConversationStopping, isTrue);

        await tester.tap(find.byTooltip('Stop response'));
        await tester.pump();
        expect(stack.gatewayClient.stopRequests, equals(['conv-1']));

        stopCompleter.complete(true);
        stack.gatewayClient.emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.stopped,
            clientMessageId: 'msg-1',
          ),
        );
        await settleLiveStreams(tester);

        expect(stack.controller.isActiveConversationWorking, isFalse);
        expect(stack.controller.isActiveConversationStopping, isFalse);
        expect(stack.controller.activeStreamingText, isNull);
        expect(
          find.bySemanticsLabel('Hold to record a voice message'),
          findsOneWidget,
        );
        expect(find.byTooltip('Stop response'), findsNothing);
      },
    );

    testWidgets('should isolate streaming state per conversation when '
        'switching threads', (tester) async {
      await tester.runAsync(() async {
        await stack.localStore.recordServerMessage(
          IncomingChatMessage(
            conversationId: 'conv-a',
            serverMessageId: 1,
            role: ChatMessageRole.user,
            content: 'Thread A prompt',
            createdAt: DateTime(2026, 12, 10, 19, 10),
          ),
        );
        await stack.localStore.recordServerMessage(
          IncomingChatMessage(
            conversationId: 'conv-b',
            serverMessageId: 2,
            role: ChatMessageRole.user,
            content: 'Thread B prompt',
            createdAt: DateTime(2026, 12, 10, 19, 12),
          ),
        );
      });

      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);

      stack.gatewayClient
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-a',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(
          const ChatDeltaEvent(
            conversationId: 'conv-a',
            delta: 'Streaming inside Thread A\n\n**Partial** answer',
          ),
        );
      await settleLiveStreams(tester);

      stack.controller.openConversation('conv-a');
      await settleLiveStreams(tester);
      expect(find.textContaining('Streaming inside Thread A'), findsOneWidget);
      expect(find.byTooltip('Stop response'), findsOneWidget);

      stack.controller.openConversation('conv-b');
      await settleLiveStreams(tester);
      expect(find.textContaining('Streaming inside Thread A'), findsNothing);
      expect(find.text('Partial answer'), findsNothing);
      expect(
        find.bySemanticsLabel('Hold to record a voice message'),
        findsOneWidget,
      );
      expect(find.byTooltip('Stop response'), findsNothing);
    });

    testWidgets(
      'should show inline composer error when stopTurn fails while keeping '
      'Stop button actionable',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        await tester.enterText(find.byType(TextField), 'Stop error check');
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);

        stack.gatewayClient
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
            ),
          )
          ..stopError = const ChatGatewayUnavailableException(
            'Hermes is unreachable',
          );
        await settleLiveStreams(tester, settleAnimations: false);

        await tester.tap(find.byTooltip('Stop response'));
        await settleLiveStreams(tester, settleAnimations: false);

        expect(find.text('Hermes is unreachable'), findsOneWidget);
        expect(find.byTooltip('Stop response'), findsOneWidget);
        expect(stack.controller.isActiveConversationStopping, isFalse);
      },
    );

    testWidgets(
      'should render New Conversation and Conversation screens in Mocha and '
      'Latte at 2x text scale without overflow',
      (tester) async {
        await tester.runAsync(() async {
          await stack.localStore.recordServerMessage(
            IncomingChatMessage(
              conversationId: 'conv-scale',
              serverMessageId: 1,
              role: ChatMessageRole.user,
              content: 'Show me a long Markdown answer with code and table.',
              createdAt: DateTime(2026, 12, 10, 19, 20),
            ),
          );
          await stack.localStore.recordServerMessage(
            IncomingChatMessage(
              conversationId: 'conv-scale',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content:
                  '### Summary\n\n- Item one\n- Item two\n\n'
                  '```json\n{"status": "ok", "emoji": "🚀"}\n```',
              createdAt: DateTime(2026, 12, 10, 19, 21),
            ),
          );
        });

        for (final theme in [ApolloTheme.dark(), ApolloTheme.light()]) {
          stack.controller.startNewConversation();
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: buildChatShell(stack, theme: theme),
            ),
          );
          await settleLiveStreams(tester);
          expect(tester.takeException(), isNull);

          stack.controller.openConversation('conv-scale');
          await settleLiveStreams(tester);
          expect(tester.takeException(), isNull);

          stack.gatewayClient
            ..emitEvent(
              const ChatTurnEvent(
                conversationId: 'conv-scale',
                status: ChatTurnStatus.started,
              ),
            )
            ..emitEvent(
              const ChatDeltaEvent(
                conversationId: 'conv-scale',
                delta: 'Streaming **large** text 🚀\n\n```dart\nfinal x = 1;\n',
              ),
            );
          await settleLiveStreams(tester);
          expect(find.byTooltip('Stop response'), findsOneWidget);
          expect(tester.takeException(), isNull);

          stack.gatewayClient.emitEvent(
            const ChatTurnEvent(
              conversationId: 'conv-scale',
              status: ChatTurnStatus.finished,
            ),
          );
          await settleLiveStreams(tester);
        }
      },
    );

    testWidgets('should reconcile newest page on open, load older history on '
        'scroll-up, and preserve scroll position on prepend', (tester) async {
      final paginatedStack = await tester.runAsync(
        () => TestChatStack.open(historyPageSize: 8),
      );
      if (paginatedStack == null) {
        fail('failed to open paginated test stack');
      }

      final baseTime = DateTime(2026, 12, 10, 18);
      await tester.runAsync(() async {
        await paginatedStack.localStore.recordHistoryBatch([
          for (var id = 9; id <= 16; id++)
            IncomingChatMessage(
              conversationId: 'conv-scroll',
              serverMessageId: id,
              role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
              content:
                  'Message #$id — line 1\nSecond line of content for height.',
              createdAt: baseTime.add(Duration(minutes: id)),
            ),
        ]);
      });

      final olderPageGate = Completer<ChatHistoryPage>();
      paginatedStack.gatewayClient
        ..syncedConversations = [
          Conversation(
            id: 'conv-scroll',
            title: 'Long thread',
            latestMessageId: 16,
            updatedAt: baseTime.add(const Duration(minutes: 16)),
          ),
        ]
        ..onFetchHistory = (request) async {
          if (request.beforeId == null) {
            return ChatHistoryPage(
              unchanged: true,
              hasMore: true,
              messages: const [],
            );
          }
          if (request.beforeId == 9) {
            return await olderPageGate.future;
          }
          return ChatHistoryPage(
            unchanged: false,
            hasMore: false,
            messages: const [],
          );
        };

      await tester.runAsync(() async {
        await paginatedStack.service.connect(testGatewayTarget());
      });

      useWindowSize(const Size(390, 500));

      await tester.pumpWidget(buildChatShell(paginatedStack));
      await settleLiveStreams(tester);

      paginatedStack.controller.openConversation('conv-scroll');
      await settleLiveStreams(tester);

      expect(paginatedStack.gatewayClient.historyRequests, hasLength(1));
      expect(
        paginatedStack.gatewayClient.historyRequests.first.beforeId,
        isNull,
      );
      expect(
        paginatedStack.gatewayClient.historyRequests.first.fingerprint,
        isNotNull,
      );

      final scrollable = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      final scrollController = scrollable.controller!;
      expect(
        find.textContaining('Message #16', findRichText: true).hitTestable(),
        findsWidgets,
      );

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
      await tester.pump();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }

      expect(paginatedStack.gatewayClient.historyRequests, hasLength(2));
      expect(
        paginatedStack.gatewayClient.historyRequests[1].beforeId,
        equals(9),
      );
      expect(
        find.byKey(const ValueKey<String>('loading-older-history')),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      final maxExtentBeforePrepend = scrollController.position.maxScrollExtent;
      final anchor = find
          .textContaining('Message #11', findRichText: true)
          .first;
      final before = tester.getTopLeft(anchor);
      olderPageGate.complete(
        ChatHistoryPage(
          unchanged: false,
          hasMore: false,
          messages: [
            for (var id = 1; id <= 8; id++)
              IncomingChatMessage(
                conversationId: 'conv-scroll',
                serverMessageId: id,
                role: id.isOdd
                    ? ChatMessageRole.user
                    : ChatMessageRole.assistant,
                content:
                    'Message #$id — line 1\nSecond line of content for height.',
                createdAt: baseTime.add(Duration(minutes: id)),
              ),
          ],
        ),
      );
      await settleLiveStreams(tester);

      expect(
        find.byKey(const ValueKey<String>('loading-older-history')),
        findsNothing,
      );
      expect(
        scrollController.position.maxScrollExtent,
        greaterThan(maxExtentBeforePrepend),
      );
      expect(tester.getTopLeft(anchor), before);
      expect(paginatedStack.controller.activeTimeline, hasLength(16));
    });

    testWidgets('should open a long cached thread on its newest page and '
        'reveal an older page on scroll-up while offline', (tester) async {
      final offline = await _openStack(
        tester,
        historyPageSize: 8,
        connectError: _relayOffline,
      );
      await _cacheThread(tester, offline, 'conv-long', messageCount: 24);
      useWindowSize(const Size(390, 500));
      await tester.pumpWidget(buildChatShell(offline));
      await settleLiveStreams(tester);

      offline.controller.openConversation('conv-long');
      await settleLiveStreams(tester);
      final shownOnOpen = offline.controller.activeTimeline.length;
      final position = _historyPosition(tester);
      final topOfNewestPage = position.maxScrollExtent;
      await _scrollTowardsOlder(tester);
      await settleLiveStreams(tester);

      expect(shownOnOpen, 8);
      expect(offline.controller.activeTimeline, hasLength(16));
      expect(position.pixels, topOfNewestPage);
      expect(position.maxScrollExtent, greaterThan(topOfNewestPage));
      expect(
        find.textContaining('Message #17', findRichText: true).hitTestable(),
        findsWidgets,
      );
      expect(offline.gatewayClient.historyRequests, isEmpty);
    });

    testWidgets(
      'should reveal an older cached page while an iPhone list springs back '
      'from a pull past its top',
      (tester) async {
        final offline = await _openStack(
          tester,
          historyPageSize: 8,
          connectError: _relayOffline,
        );
        await _cacheThread(tester, offline, 'conv-long', messageCount: 24);
        useWindowSize(const Size(390, 500));
        await tester.pumpWidget(buildChatShell(offline));
        await settleLiveStreams(tester);
        offline.controller.openConversation('conv-long');
        await settleLiveStreams(tester);

        final position = _historyPosition(tester);
        await _scrollTowardsOlder(tester);
        final pulledTo = position.pixels;
        await settleLiveStreams(tester);

        expect(offline.controller.activeTimeline, hasLength(16));
        expect(position.pixels, pulledTo);
        expect(
          find.textContaining('Message #16', findRichText: true).hitTestable(),
          findsWidgets,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets('should reveal cached messages at once while it verifies the '
        'next older page with Hermes', (tester) async {
      final online = await _openStack(tester, historyPageSize: 8);
      await _cacheThread(tester, online, 'conv-long', messageCount: 24);
      final olderPage = Completer<ChatHistoryPage>();
      online.gatewayClient
        ..syncedConversations = [
          Conversation(
            id: 'conv-long',
            title: 'Long thread',
            latestMessageId: 24,
            updatedAt: DateTime(2026, 12, 10, 18, 24),
          ),
        ]
        ..onFetchHistory = (request) async {
          if (request.beforeId != null) return await olderPage.future;
          return ChatHistoryPage(
            unchanged: true,
            hasMore: true,
            messages: const [],
          );
        };
      useWindowSize(const Size(390, 500));
      await tester.pumpWidget(buildChatShell(online));
      await settleLiveStreams(tester);
      online.controller.openConversation('conv-long');
      await settleLiveStreams(tester);

      await _scrollTowardsOlder(tester);
      await settleLiveStreams(tester, settleAnimations: false);
      final shownWhileVerifying = online.controller.activeTimeline.length;
      final wasVerifying = online.controller.isLoadingOlderHistory;
      olderPage.complete(
        ChatHistoryPage(unchanged: true, hasMore: true, messages: const []),
      );
      await settleLiveStreams(tester);

      expect(shownWhileVerifying, 16);
      expect(wasVerifying, isTrue);
      expect(online.gatewayClient.historyRequests.map((r) => r.beforeId), [
        null,
        17,
      ]);
      expect(online.controller.activeTimeline, hasLength(16));
      expect(online.controller.isLoadingOlderHistory, isFalse);
      expect(online.controller.canLoadOlderHistory, isTrue);
    });

    testWidgets('should hold back the inbox card that started a thread until '
        'its oldest cached message is shown', (tester) async {
      final offline = await _openStack(
        tester,
        historyPageSize: 8,
        connectError: _relayOffline,
      );
      await _cacheThread(tester, offline, 'conv-seeded', messageCount: 12);
      await tester.runAsync(
        () => offline.localStore.upsertInboxCards([
          InboxCard(
            cardId: 7,
            title: 'Backup check',
            content: 'NAS unreachable',
            createdAt: DateTime(2026, 12, 10, 17),
            isRead: true,
            conversationId: 'conv-seeded',
          ),
        ]),
      );
      useWindowSize(const Size(390, 500));
      await tester.pumpWidget(buildChatShell(offline));
      await settleLiveStreams(tester);
      final seed = find.byKey(const ValueKey<String>('inbox-thread-seed'));

      offline.controller.openConversation('conv-seeded');
      await settleLiveStreams(tester);
      final seedsOnNewestPage = seed.evaluate().length;
      await _scrollTowardsOlder(tester);
      await settleLiveStreams(tester);
      await _scrollTowardsOlder(tester);
      await settleLiveStreams(tester);

      expect(seedsOnNewestPage, 0);
      expect(offline.controller.activeTimeline, hasLength(12));
      expect(offline.controller.canLoadOlderHistory, isFalse);
      expect(seed, findsOneWidget);
    });

    testWidgets('should show a revisited conversation before its first frame, '
        'as far back and at the place it was left', (tester) async {
      final offline = await _openStack(
        tester,
        historyPageSize: 8,
        connectError: _relayOffline,
      );
      await _cacheThread(tester, offline, 'conv-long', messageCount: 24);
      await _cacheThread(tester, offline, 'conv-other', messageCount: 2);
      useWindowSize(const Size(390, 500));
      await tester.pumpWidget(buildChatShell(offline));
      await settleLiveStreams(tester);
      offline.controller.openConversation('conv-long');
      await settleLiveStreams(tester);
      await _scrollTowardsOlder(tester);
      await settleLiveStreams(tester);
      final anchor = find.textContaining('Message #17', findRichText: true);
      final place = tester.getTopLeft(anchor.first);
      offline.controller.openConversation('conv-other');
      await settleLiveStreams(tester);

      offline.controller.openConversation('conv-long');
      final shownBeforeFirstFrame = offline.controller.activeTimeline.length;
      await settleLiveStreams(tester);

      expect(shownBeforeFirstFrame, 16);
      expect(offline.controller.activeTimeline, hasLength(16));
      expect(tester.getTopLeft(anchor.first), place);
    });

    testWidgets('should keep the oldest message a reader left on screen when '
        'replies arrived while they were away', (tester) async {
      final offline = await _openStack(
        tester,
        historyPageSize: 8,
        connectError: _relayOffline,
      );
      await _cacheThread(tester, offline, 'conv-long', messageCount: 24);
      await _cacheThread(tester, offline, 'conv-other', messageCount: 2);
      useWindowSize(const Size(390, 500));
      await tester.pumpWidget(buildChatShell(offline));
      await settleLiveStreams(tester);
      offline.controller.openConversation('conv-long');
      await settleLiveStreams(tester);
      await _scrollTowardsOlder(tester);
      await settleLiveStreams(tester);
      final shownWhenLeft = offline.controller.activeTimeline.length;
      offline.controller.openConversation('conv-other');
      await settleLiveStreams(tester);
      await tester.runAsync(
        () => offline.localStore.recordHistoryBatch([
          for (var id = 25; id <= 29; id++)
            IncomingChatMessage(
              conversationId: 'conv-long',
              serverMessageId: id,
              role: ChatMessageRole.assistant,
              content: 'Message #$id — arrived while away',
              createdAt: DateTime(2026, 12, 10, 19, id),
            ),
        ]),
      );

      offline.controller.openConversation('conv-long');
      await settleLiveStreams(tester);

      expect(shownWhenLeft, 16);
      expect(offline.controller.activeTimeline, hasLength(21));
      expect(
        find.textContaining('Message #17', findRichText: true).hitTestable(),
        findsWidgets,
      );
    });

    testWidgets('should keep the reading position when a message gains its '
        'server ID as a reply arrives', (tester) async {
      final offline = await _openStack(
        tester,
        historyPageSize: 20,
        connectError: _relayOffline,
      );
      useWindowSize(const Size(390, 500));
      await _cacheThread(tester, offline, 'conv-gain', messageCount: 8);
      final sentAt = DateTime(2026, 12, 10, 19);
      IncomingChatMessage question({int? serverMessageId}) =>
          IncomingChatMessage(
            conversationId: 'conv-gain',
            clientMessageId: 'resent',
            serverMessageId: serverMessageId,
            role: ChatMessageRole.user,
            content: 'Resent question\n${'more detail\n' * 20}',
            createdAt: sentAt,
          );
      await tester.runAsync(
        () => offline.localStore.recordServerMessage(question()),
      );
      await tester.pumpWidget(buildChatShell(offline));
      offline.controller.openConversation('conv-gain');
      await settleLiveStreams(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 100));
      await tester.pumpAndSettle();
      final row = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.textContaining('Resent question'),
      );
      final before = tester.getTopLeft(row.first);

      await tester.runAsync(
        () => offline.localStore.recordHistoryBatch([
          question(serverMessageId: 9),
          IncomingChatMessage(
            conversationId: 'conv-gain',
            serverMessageId: 10,
            role: ChatMessageRole.assistant,
            content: 'First line\n\nSecond line\n\nThird line',
            createdAt: sentAt.add(const Duration(minutes: 1)),
          ),
        ]),
      );
      await settleLiveStreams(tester);

      final messages = [
        for (final entry
            in offline.controller.activeTimeline
                .whereType<PersistedMessageEntry>())
          entry.message.serverMessageId,
      ];
      expect(messages, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      expect(tester.getTopLeft(row.first), before);
    });

    testWidgets('should reopen a thread that was left at its newest message '
        'on the newest page only', (tester) async {
      final offline = await _openStack(
        tester,
        historyPageSize: 8,
        connectError: _relayOffline,
      );
      await _cacheThread(tester, offline, 'conv-long', messageCount: 24);
      await _cacheThread(tester, offline, 'conv-other', messageCount: 2);
      useWindowSize(const Size(390, 500));
      await tester.pumpWidget(buildChatShell(offline));
      await settleLiveStreams(tester);
      offline.controller.openConversation('conv-long');
      await settleLiveStreams(tester);
      await _scrollTowardsOlder(tester);
      await settleLiveStreams(tester);
      final shownAfterScrollUp = offline.controller.activeTimeline.length;
      _historyPosition(tester).jumpTo(0);
      await settleLiveStreams(tester);
      offline.controller.openConversation('conv-other');
      await settleLiveStreams(tester);

      offline.controller.openConversation('conv-long');
      final shownBeforeFirstFrame = offline.controller.activeTimeline.length;
      await settleLiveStreams(tester);

      expect(shownAfterScrollUp, 16);
      expect(shownBeforeFirstFrame, 8);
      expect(offline.controller.activeTimeline, hasLength(8));
      expect(offline.controller.canLoadOlderHistory, isTrue);
      expect(
        find.textContaining('Message #24', findRichText: true).hitTestable(),
        findsWidgets,
      );
    });

    testWidgets(
      'should keep a new draft private until the relay reconnects and the '
      'user sends it',
      (tester) async {
        stack.gatewayClient.connectError =
            const ChatGatewayUnavailableException(
              'relay offline',
              reason: ChatUnreachableReason.relay,
            );
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        final banner = find.text("Can't reach the relay");
        final input = find.byType(TextField);
        expect(banner, findsOneWidget);
        expect(
          tester.getTopLeft(banner).dy,
          greaterThanOrEqualTo(
            tester.getBottomLeft(find.byType(ChatTopBar).first).dy,
          ),
        );
        expect(tester.getBottomLeft(banner).dy, lessThan(120));
        const draft = 'Compare São Paulo and 東京\n帰りは金曜日';
        await tester.enterText(input, draft);
        await tester.pump();
        expect(
          tester.getSemantics(find.bySemanticsLabel('Send message')),
          isSemantics(hasEnabledState: true, isEnabled: false),
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await settleLiveStreams(tester);
        expect(await stack.controller.submitMessage(draft), isFalse);
        expect(stack.controller.activeConversationId, isNull);
        expect(stack.controller.conversations, isEmpty);
        expect(await tester.runAsync(stack.outbox.listNextPending), isEmpty);

        stack.gatewayClient.connectError = null;
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);
        expect(banner, findsNothing);
        expect(find.text(draft), findsOneWidget);
        expect(stack.gatewayClient.sentMessages, isEmpty);
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages.single.text, draft);
      },
    );

    testWidgets(
      'should flush messages queued for Hermes but retain unsent drafts '
      'when the relay goes down',
      (tester) async {
        final offlineTime = DateTime(2026, 12, 10, 19, 21);
        final offlineStack = await TestChatStack.open(
          initialTime: offlineTime,
          connectError: const ChatGatewayUnavailableException(
            'Hermes gateway is currently unavailable (close code 4404)',
          ),
        );

        await offlineStack.db.saveConversation(
          Conversation(
            id: 'conv-lisbon',
            title: 'Lisbon in March',
            latestMessageId: 2,
            latestMessagePreview: 'A checked bag is €35 each way.',
            updatedAt: offlineTime.subtract(const Duration(minutes: 5)),
          ),
        );
        await offlineStack.messages.upsertAll([
          IncomingChatMessage(
            conversationId: 'conv-lisbon',
            serverMessageId: 1,
            role: ChatMessageRole.user,
            content: "What's the baggage allowance?",
            createdAt: offlineTime.subtract(const Duration(minutes: 6)),
          ),
          IncomingChatMessage(
            conversationId: 'conv-lisbon',
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content:
                'One cabin bag up to 10 kg and one personal item. '
                'A checked bag is €35 each way.',
            createdAt: offlineTime.subtract(const Duration(minutes: 5)),
          ),
        ]);

        await tester.pumpWidget(buildChatShell(offlineStack));
        await settleLiveStreams(tester);

        expect(find.text('Hermes is out of reach'), findsOneWidget);

        offlineStack.clock.advance(const Duration(seconds: 6));
        offlineStack.controller.openConversation('conv-lisbon');
        await settleLiveStreams(tester, settleAnimations: false);

        expect(find.text('Lisbon in March'), findsOneWidget);
        expect(find.text('Hermes is out of reach'), findsOneWidget);
        expect(find.text('Since 7:21 PM'), findsOneWidget);

        await tester.enterText(
          find.byType(TextField),
          'Add a checked bag for the way back.',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);

        expect(
          find.text('Add a checked bag for the way back.'),
          findsOneWidget,
        );
        expect(find.text('Sends when Hermes is back'), findsOneWidget);
        expect(offlineStack.gatewayClient.sentMessages, isEmpty);

        const draft = 'And reserve seat 12A.';
        await tester.enterText(find.byType(TextField), draft);
        await tester.pump();
        offlineStack.gatewayClient.connectError =
            const ChatGatewayUnavailableException(
              'failed to connect to relay',
              reason: ChatUnreachableReason.relay,
            );
        expect(offlineStack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);

        expect(find.text("Can't reach the relay"), findsOneWidget);
        expect(find.text('Since 7:21 PM'), findsOneWidget);
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);
        expect(await offlineStack.controller.submitMessage(draft), isFalse);
        expect(find.text('Sends when Hermes is back'), findsOneWidget);

        offlineStack.gatewayClient.connectError = null;
        expect(offlineStack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);

        expect(find.text("Can't reach the relay"), findsNothing);
        expect(find.text('Hermes is out of reach'), findsNothing);
        expect(find.text('Since 7:21 PM'), findsNothing);
        expect(find.text(draft), findsOneWidget);
        expect(
          offlineStack.gatewayClient.sentMessages.map((m) => m.text).toList(),
          equals(['Add a checked bag for the way back.']),
        );
      },
    );

    testWidgets(
      'should show Not sent with Try again on rejected send and retry on tap',
      (tester) async {
        stack.gatewayClient.sendError = const ChatSendRejectedException(
          'message rejected',
        );

        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        await tester.enterText(
          find.byType(TextField),
          'Add a checked bag for the way back.',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);

        expect(find.text('Not sent'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);

        stack.gatewayClient
          ..sendError = null
          ..connectError = const ChatGatewayUnavailableException(
            'relay offline',
            reason: ChatUnreachableReason.relay,
          )
          ..emitConnectionState(ChatGatewayConnectionState.disconnected);
        await settleLiveStreams(tester);
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);
        expect(find.text('Try again'), findsNothing);
        await stack.controller.retryOutboxMessage('msg-1');
        expect(find.text('Not sent'), findsOneWidget);

        stack.gatewayClient.connectError = null;
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages, hasLength(1));
        await tester.tap(find.text('Try again'));
        await settleLiveStreams(tester);

        expect(find.text('Not sent'), findsNothing);
        expect(stack.gatewayClient.sentMessages, hasLength(2));
      },
    );

    testWidgets(
      'should show Try again button on failed turn and send /retry on tap',
      (tester) async {
        await tester.pumpWidget(buildChatShell(stack));
        await settleLiveStreams(tester);

        await tester.enterText(
          find.byType(TextField),
          'Free up some space on the NAS.',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);

        const failureText =
            "Something went wrong and I couldn't finish this reply. "
            'The AI model service rejected the request.';
        await tester.runAsync(
          () => stack.conversations.updateTitle('conv-1', title: 'NAS storage'),
        );
        stack.gatewayClient
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              clientMessageId: 'msg-1',
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 1,
                clientMessageId: 'msg-1',
                role: ChatMessageRole.user,
                content: 'Free up some space on the NAS.',
                createdAt: stack.clock.now(),
              ),
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 2,
                role: ChatMessageRole.assistant,
                content: failureText,
                createdAt: stack.clock.now().add(const Duration(seconds: 2)),
              ),
            ),
          )
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.failed,
              clientMessageId: 'msg-1',
              error: 'HTTP 500: upstream rejected',
            ),
          );
        await settleLiveStreams(tester);

        expect(find.text(failureText), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('retry-failed-turn-button')),
          findsOneWidget,
        );
        expect(find.text('Try again'), findsOneWidget);

        stack.gatewayClient
          ..syncedConversations = [
            Conversation(
              id: 'conv-1',
              updatedAt: stack.clock.now(),
              latestMessageId: 2,
            ),
          ]
          ..connectError = const ChatGatewayUnavailableException(
            'relay offline',
            reason: ChatUnreachableReason.relay,
          )
          ..emitConnectionState(ChatGatewayConnectionState.disconnected);
        await settleLiveStreams(tester);
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);
        await tester.tap(find.text('Try again'));
        await stack.controller.retryActiveFailedTurn();
        await settleLiveStreams(tester);
        expect(find.text('Try again'), findsOneWidget);
        expect(await tester.runAsync(stack.outbox.listNextPending), isEmpty);

        stack.gatewayClient.connectError = null;
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages, hasLength(1));
        await tester.tap(
          find.byKey(const ValueKey<String>('retry-failed-turn-button')),
        );
        await settleLiveStreams(tester);

        expect(
          find.byKey(const ValueKey<String>('retry-failed-turn-button')),
          findsNothing,
        );
        expect(
          stack.gatewayClient.sentMessages.last.text,
          equals(retryTurnCommandText),
        );
      },
    );

    testWidgets(
      'should render offline banner, queued bubble, failed send, and failed '
      'turn retry at 2x text scale in Mocha and Latte without overflow',
      (tester) async {
        final offlineTime = DateTime(2026, 12, 10, 19, 21);
        final scaledStack = await tester.runAsync(
          () => TestChatStack.open(
            initialTime: offlineTime,
            connectError: const ChatGatewayUnavailableException(
              'Hermes gateway is currently unavailable (close code 4404)',
            ),
          ),
        );
        if (scaledStack == null) {
          fail('failed to open scaled test stack');
        }

        await tester.runAsync(() async {
          await scaledStack.db.saveConversation(
            Conversation(
              id: 'conv-scale',
              title: 'Lisbon in March',
              latestMessageId: 1,
              latestMessagePreview: 'A checked bag is €35 each way.',
              updatedAt: offlineTime.subtract(const Duration(minutes: 5)),
            ),
          );
          await scaledStack.messages.upsertAll([
            IncomingChatMessage(
              conversationId: 'conv-scale',
              serverMessageId: 1,
              role: ChatMessageRole.assistant,
              content: 'A checked bag is €35 each way.',
              createdAt: offlineTime.subtract(const Duration(minutes: 5)),
            ),
          ]);
          await scaledStack.outbox.enqueue(
            OutboxMessage(
              clientMessageId: 'msg-queued',
              conversationId: 'conv-scale',
              text: 'Add a checked bag for the way back.',
              createdAt: offlineTime.add(const Duration(minutes: 1)),
            ),
          );
          await scaledStack.outbox.enqueue(
            OutboxMessage(
              clientMessageId: 'msg-failed',
              conversationId: 'conv-scale',
              text: 'Also book seat 12A ✈️',
              status: OutboxMessageStatus.failed,
              createdAt: offlineTime.add(const Duration(minutes: 2)),
            ),
          );
        });

        scaledStack.gatewayClient.emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-scale',
            status: ChatTurnStatus.failed,
            error: 'The AI model service rejected the request.',
          ),
        );

        for (final theme in [ApolloTheme.dark(), ApolloTheme.light()]) {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(2),
              ),
              child: buildChatShell(scaledStack, theme: theme),
            ),
          );
          await settleLiveStreams(tester);
          expect(tester.takeException(), isNull);

          scaledStack.controller.openConversation('conv-scale');
          await settleLiveStreams(tester);
          expect(tester.takeException(), isNull);
          scaledStack.controller.startNewConversation();
          await settleLiveStreams(tester);
        }
      },
    );
  });
}
