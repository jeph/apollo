import 'dart:async';
import 'dart:math';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

const _lease = 'lease';
const _gym = 'gym';

List<int> _ids(int first, int last) => [
  for (var id = first; id <= last; id++) id,
];

List<int?> _shown(ChatController chat) => [
  for (final entry in chat.activeTimeline)
    if (entry is PersistedMessageEntry) entry.message.serverMessageId,
];

String _textOf(ChatTimelineEntry entry) => switch (entry) {
  PersistedMessageEntry(:final message) => message.content,
  OutboxMessageEntry(:final outboxMessage) => outboxMessage.text,
};

void main() {
  group('Opening a message', () {
    late TestChatStack stack;
    late ChatController chat;
    late int newest;
    late Map<int, String> edits;

    IncomingChatMessage message(String conversationId, int id) =>
        IncomingChatMessage(
          conversationId: conversationId,
          serverMessageId: id,
          role: id.isEven ? ChatMessageRole.assistant : ChatMessageRole.user,
          content: edits[id] ?? 'Message $id. ${'words ' * (id % 40)}',
          createdAt: DateTime.utc(2026).add(Duration(minutes: id)),
        );

    Future<ChatHistoryPage> serve(RecordedHistoryFetch request) async {
      final limit = request.limit!;
      final after = request.afterId;
      final before = request.beforeId ?? newest + 1;
      final first = after == null ? max(1, before - limit) : after + 1;
      final last = min(newest, after == null ? before - 1 : after + limit);
      return ChatHistoryPage(
        conversationId: request.conversationId,
        unchanged: false,
        messages: [
          for (final id in _ids(first, last))
            message(request.conversationId, id),
        ],
        hasMore: after == null ? first > 1 : last < newest,
        fingerprint: 'v2:$first',
      );
    }

    Completer<void> holdLoads() {
      final gate = Completer<void>();
      stack.gatewayClient.onFetchHistory = (request) async {
        await gate.future;
        return await serve(request);
      };
      return gate;
    }

    void receiveNext() {
      newest++;
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(message(_lease, newest)),
      );
    }

    Future<void> open(String conversationId, [int? messageId]) async {
      chat.openConversation(conversationId, messageId: messageId);
      await pumpEventQueue();
    }

    setUp(() async {
      newest = 3000;
      edits = {};
      stack = await TestChatStack.open();
      chat = stack.controller;
      stack.gatewayClient
        ..onFetchHistory = serve
        ..syncedConversations = [
          for (final id in [_lease, _gym])
            ChatConversationSummary(
              conversationId: id,
              title: id,
              latestMessageId: newest,
              lastReadMessageId: newest,
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
        ];
      await chat.attachGateway(
        ChatGatewayTarget(
          relayUri: Uri.parse('wss://relay.example.test'),
          mailboxId: 'mailbox-1',
          deviceId: 'device-1',
          deviceSecret: Uint8List(32),
          pluginPublicKey: Uint8List(32),
        ),
      );
      await pumpEventQueue();
    });
    tearDown(() => stack.dispose());

    test('should focus a message on screen without loading anything', () async {
      await open(_lease);
      stack.gatewayClient.historyRequests.clear();

      await open(_lease, 2960);

      expect(chat.focus?.serverMessageId, 2960);
      expect(_shown(chat), _ids(2951, 3000));
      expect(stack.gatewayClient.historyRequests, isEmpty);
    });

    test('should open an ordinary chat when the message is near its '
        'end', () async {
      await open(_lease, 2990);

      expect(chat.reachesNewest, isTrue);
      expect(chat.focus?.serverMessageId, 2990);
      expect(_shown(chat), _ids(2951, 3000));

      receiveNext();
      await pumpEventQueue();
      expect(_shown(chat), _ids(2951, 3001));
    });

    test('should open the chat normally when the message cannot be '
        'found', () async {
      await open(_lease, 1000);

      await open(_lease, 9000);

      expect(chat.isLocatingFocus, isFalse);
      expect(chat.focus, isNull);
      expect(_shown(chat), _ids(2951, 3000));
    });

    test('should move from one old message to a distant one', () async {
      await open(_lease, 1000);
      expect(_shown(chat), _ids(976, 1025));

      chat.openConversation(_lease, messageId: 2000);
      expect(chat.isLocatingFocus, isTrue);
      await pumpEventQueue();

      expect(chat.isLocatingFocus, isFalse);
      expect(chat.focus?.serverMessageId, 2000);
      expect(chat.reachesNewest, isFalse);
      expect(_shown(chat), _ids(1976, 2025));
    });

    test('should stay at a message picked while other messages '
        'load', () async {
      await open(_lease, 1000);
      final loads = [chat.jumpToNewest(), chat.loadNewerHistory()];

      await open(_lease, 1010);
      await loads.wait;

      expect(chat.focus?.serverMessageId, 1010);
      expect(chat.isLoadingNewerHistory, isFalse);
      expect(_shown(chat), _ids(976, 1025));
    });

    test('should add one page at each end when loads overlap', () async {
      await open(_lease, 1000);
      stack.gatewayClient.historyRequests.clear();

      final loads = [
        chat.loadOlderHistory(),
        chat.loadNewerHistory(),
        chat.loadOlderHistory(),
        chat.loadNewerHistory(),
      ];
      expect(chat.isLoadingOlderHistory, isTrue);
      expect(chat.canLoadOlderHistory, isFalse);
      expect(chat.isLoadingNewerHistory, isTrue);
      await loads.wait;

      expect(chat.isLoadingOlderHistory, isFalse);
      expect(chat.canLoadOlderHistory, isTrue);
      expect(chat.isLoadingNewerHistory, isFalse);
      expect(_shown(chat), _ids(926, 1075));
      expect(stack.gatewayClient.historyRequests, hasLength(2));
    });

    test('should leave a new message unread and out of sight until the '
        'newest one is reached', () async {
      await open(_lease, 2940);
      chat.setAtBottom(chat.page, atBottom: true);

      receiveNext();
      await pumpEventQueue();
      chat.markVisibleConversationRead();
      await pumpEventQueue();

      expect(_shown(chat), _ids(2916, 2965));
      expect(chat.atBottom, isFalse);
      expect(chat.isConversationUnread(_lease), isTrue);
      expect(stack.gatewayClient.conversationReads, isEmpty);

      await chat.loadNewerHistory();
      expect(_shown(chat), _ids(2916, 3001));
      chat.markVisibleConversationRead();
      await pumpEventQueue();
      expect(stack.gatewayClient.conversationReads, [
        (conversationId: _lease, throughId: 3001),
      ]);
    });

    test('should become an ordinary chat without losing a message on the '
        'way', () async {
      await open(_lease, 2940);
      final focus = chat.focus;
      final updates = [_shown(chat)];
      chat.addListener(() {
        final shown = _shown(chat);
        if (!listEquals(shown, updates.last)) updates.add(shown);
      });

      await chat.loadNewerHistory();
      expect(chat.reachesNewest, isTrue);
      receiveNext();
      await pumpEventQueue();

      expect(chat.focus, same(focus));
      expect(updates, [_ids(2916, 2965), _ids(2916, 3000), _ids(2916, 3001)]);
    });

    test('should pick up an edit made while reading old messages', () async {
      await open(_lease, 2940);
      stack.gatewayClient.onFetchHistory = (request) async {
        final page = await serve(request);
        if (request.afterId != null) edits[2990] = 'Edited';
        return page;
      };
      await chat.loadNewerHistory();
      await pumpEventQueue();

      expect(chat.reachesNewest, isTrue);
      expect(_textOf(chat.activeTimeline[2990 - 2916]), 'Edited');
    });

    test('should keep a live edit of an old message on reaching the newest '
        'one', () async {
      await open(_lease, 2800);
      await chat.loadNewerHistory();
      edits[2860] = 'Edited';
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(message(_lease, 2860)),
      );
      await pumpEventQueue();

      while (!chat.reachesNewest) {
        await chat.loadNewerHistory();
      }
      await pumpEventQueue();

      expect(_shown(chat), _ids(2776, 3000));
      expect(_textOf(chat.activeTimeline[2860 - 2776]), 'Edited');
    });

    test('should continue above the messages it has shown after reaching the '
        'newest one', () async {
      await open(_lease, 2800);
      while (!chat.reachesNewest) {
        await chat.loadNewerHistory();
      }
      await pumpEventQueue();

      await chat.loadOlderHistory();
      await pumpEventQueue();

      expect(stack.gatewayClient.historyRequests.last.beforeId, 2776);
      expect(_shown(chat), _ids(2726, 3000));
    });

    test('should show a sent message below the newest one', () async {
      await open(_lease, 1000);

      final sent = chat.submitMessage('What about now?');
      expect(await sent, isTrue);
      expect(chat.reachesNewest, isTrue);
      expect(chat.focus, isNull);
      expect(_shown(chat), _ids(2951, 3000));
      await pumpEventQueue();

      expect(_textOf(chat.activeTimeline.last), 'What about now?');
      expect(stack.gatewayClient.sentMessages.single.text, 'What about now?');
    });

    test('should stay at the old messages when nothing valid was '
        'sent', () async {
      await open(_lease, 1000);
      final focus = chat.focus;

      expect(await chat.submitMessage('  '), isFalse);

      expect(chat.focus, same(focus));
      expect(_shown(chat), _ids(976, 1025));
    });

    test('should stop looking for a message once another is sent', () async {
      await open(_lease);
      final held = holdLoads();
      await open(_lease, 1000);

      await chat.submitMessage('Never mind');
      held.complete();
      await pumpEventQueue();

      expect(chat.isLocatingFocus, isFalse);
      expect(chat.focus, isNull);
      expect(_shown(chat), _ids(2951, 3000));
      expect(_textOf(chat.activeTimeline.last), 'Never mind');
    });

    test('should show the newest messages by the time a jump there is '
        'done', () async {
      await open(_lease, 1000);

      await chat.jumpToNewest();

      expect(chat.focus, isNull);
      expect(_shown(chat), _ids(2951, 3000));
    });

    test('should forget old messages and running loads once left', () async {
      await open(_gym);
      await open(_lease, 1000);
      final held = holdLoads();
      final load = chat.loadNewerHistory();
      await open(_gym);
      chat.openConversation(_lease, messageId: 2000);
      await open(_gym);

      held.complete();
      await load;
      await pumpEventQueue();

      expect(chat.activeConversationId, _gym);
      expect(chat.focus, isNull);
      expect(_shown(chat), _ids(2951, 3000));

      await open(_lease);
      expect(_shown(chat), _ids(2951, 3000));
    });

    test('should show only messages, and still a question, away from the '
        'newest one', () async {
      await open(_lease);
      stack.gatewayClient.sendError = const ChatGatewayUnavailableException(
        'Relay closed',
      );
      await chat.submitMessage('Queued');
      await pumpEventQueue();
      expect(chat.activeTimeline.last, isA<OutboxMessageEntry>());
      final question = ChatActivePrompt(
        promptId: 'clarify:time',
        conversationId: _lease,
        kind: ChatPromptKind.question,
        timestamp: DateTime.utc(2026, 12),
        question: ChatQuestionPrompt(question: 'Which time?'),
      );

      await open(_lease, 1000);
      stack.gatewayClient.emitEvent(ChatPromptEvent(question));
      await pumpEventQueue();

      expect(chat.activeTimeline, everyElement(isA<PersistedMessageEntry>()));
      expect(_shown(chat), _ids(976, 1025));
      expect(chat.activePrompt, question);
    });

    test('should stay at the old messages through a lost connection', () async {
      await open(_lease, 1000);
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await pumpEventQueue();
      await chat.loadNewerHistory();
      expect(_shown(chat), _ids(976, 1025));

      stack.delayScheduler.fireNext();
      await pumpEventQueue();
      expect(chat.connectionSnapshot.isConnected, isTrue);
      expect(_shown(chat), _ids(976, 1025));

      await chat.loadNewerHistory();
      expect(_shown(chat), _ids(976, 1075));
    });

    for (final (removal, remove) in [
      ('its chat is deleted', () => chat.deleteConversation(_lease)),
      ('local data is cleared', () => chat.clearLocalData()),
    ]) {
      test('should close old messages when $removal', () async {
        await open(_lease, 1000);

        await remove();
        await pumpEventQueue();

        expect(chat.activeConversationId, isNull);
        expect(chat.reachesNewest, isTrue);
        expect(chat.activeTimeline, isEmpty);
      });
    }

    test('should leave the same chat in another view where it is', () async {
      final bubble = chat.createView();
      addTearDown(bubble.dispose);
      await open(_lease);

      bubble.openConversation(_lease, messageId: 1000);
      await pumpEventQueue();

      expect(_shown(bubble), _ids(976, 1025));
      expect(_shown(chat), _ids(2951, 3000));
    });

    group('on screen', () {
      final history = find.byType(CustomScrollView);
      final jumpButton = find.byTooltip('Jump to bottom');

      Finder shown(int id) =>
          find.textContaining('Message $id.', findRichText: true).hitTestable();

      Future<void> show(WidgetTester tester) async {
        usePhoneSize();
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            home: ListenableBuilder(
              listenable: chat,
              builder: (context, _) => ConversationScreen.fromController(
                controller: chat,
                onOpenMenu: () {},
              ),
            ),
          ),
        );
        await settleLiveStreams(tester);
      }

      testWidgets('should lay out only the messages around one 2,000 back', (
        tester,
      ) async {
        chat.openConversation(_lease);
        await show(tester);
        final built = <String>{};
        debugOnRebuildDirtyWidget = (element, _) {
          if (element.widget case ApolloMarkdownBody(:final data)) {
            built.add(data);
          }
        };

        chat.openConversation(_lease, messageId: 1000);
        await settleLiveStreams(tester);
        debugOnRebuildDirtyWidget = null;

        expect(shown(1000), findsOneWidget);
        expect(built.length, inInclusiveRange(1, 50));
      });

      testWidgets('should return to the newest message when the chat is '
          'opened again', (tester) async {
        chat.openConversation(_lease, messageId: 1000);
        await show(tester);
        expect(shown(1000), findsOneWidget);

        chat.openConversation(_lease);
        await settleLiveStreams(tester);

        expect(shown(3000), findsOneWidget);
        expect(jumpButton, findsNothing);
        expect(chat.atBottom, isTrue);
      });

      testWidgets('should scroll down into the live chat and follow its '
          'reply', (tester) async {
        chat.openConversation(_lease, messageId: 2940);
        await show(tester);
        final now = stack.clock.now();
        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: _lease,
              status: ChatTurnStatus.started,
              timestamp: now,
            ),
          )
          ..emitEvent(
            ChatDeltaEvent(
              conversationId: _lease,
              delta: 'Streaming now',
              timestamp: now,
            ),
          );
        await settleLiveStreams(tester, settleAnimations: false);
        final reply = find.text('Streaming now', findRichText: true);
        expect(reply, findsNothing);

        for (var i = 0; i < 40 && !chat.atBottom; i++) {
          await tester.drag(history, const Offset(0, -500));
          await settleLiveStreams(tester, settleAnimations: false);
        }

        expect(reply.hitTestable(), findsOneWidget);
        expect(shown(3000), findsOneWidget);
        expect(jumpButton, findsNothing);
      });
    });
  });
}
