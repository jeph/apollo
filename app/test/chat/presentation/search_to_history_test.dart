import 'dart:math';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/message_search_controller.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

const _newest = 2500;
const _titles = {'lease': 'Lease renewal', 'gym': 'Gym membership'};

final Finder _history = find.byType(CustomScrollView);
final Finder _jumpButton = find.byTooltip('Jump to bottom');
final RegExp _messageNumber = RegExp(r'^Message (\d+)\.');

IncomingChatMessage _message(String conversationId, int id) =>
    IncomingChatMessage(
      conversationId: conversationId,
      serverMessageId: id,
      role: id.isEven ? ChatMessageRole.assistant : ChatMessageRole.user,
      content: 'Message $id. ${'words ' * (id % 13)}',
      createdAt: DateTime.utc(2026).add(Duration(minutes: id)),
    );

List<int> _ids(int first, int last) => [
  for (var id = first; id <= last; id++) id,
];

Map<int, double> _messagesOnScreen(WidgetTester tester) {
  final viewport = tester.getRect(_history);
  final found = <(double, int)>[];
  void visit(RenderObject object) {
    object.visitChildren(visit);
    final text = switch (object) {
      RenderParagraph(:final text) => text.toPlainText(),
      RenderEditable(:final text?) => text.toPlainText(),
      _ => '',
    };
    final number = _messageNumber.firstMatch(text)?.group(1);
    if (number == null) return;
    final box = object as RenderBox;
    final bounds = box.localToGlobal(Offset.zero) & box.size;
    if (bounds.overlaps(viewport)) found.add((bounds.top, int.parse(number)));
  }

  visit(tester.renderObject(_history));
  found.sort((a, b) => a.$1.compareTo(b.$1));
  final ids = [for (final (_, id) in found) id];
  expect(ids, _ids(ids.first, ids.last));
  return {for (final (top, id) in found) id: top};
}

void main() {
  group('Reading a 2,500-message chat from a search result', () {
    late TestChatStack stack;
    late int servedMessages;
    final input = find.byKey(const ValueKey('chat-composer-input'));
    final searchField = find.descendant(
      of: find.byType(ConversationsScreen),
      matching: find.byType(TextField),
    );

    Future<ChatHistoryPage> serve(RecordedHistoryFetch request) async {
      final limit = request.limit!;
      final after = request.afterId;
      final before = request.beforeId ?? _newest + 1;
      final first = after == null ? max(1, before - limit) : after + 1;
      final last = min(_newest, after == null ? before - 1 : after + limit);
      final ids = _ids(first, last);
      servedMessages += ids.length;
      return ChatHistoryPage(
        conversationId: request.conversationId,
        unchanged: false,
        messages: [for (final id in ids) _message(request.conversationId, id)],
        hasMore: after == null ? first > 1 : last < _newest,
        fingerprint: 'v2:$first',
      );
    }

    MessageMatchPage findMessage(String query, int? beforeId) {
      final id = int.parse(query.split(' ').last);
      return (
        hasMore: false,
        matches: [
          MessageMatch(
            conversationId: 'lease',
            messageId: id,
            role: _message('lease', id).role,
            sentAt: _message('lease', id).createdAt,
            matchCount: 1,
            snippet: [SnippetPart('Message $id', isMatch: true)],
          ),
        ],
      );
    }

    setUp(() async {
      usePhoneSize();
      servedMessages = 0;
      stack = await TestChatStack.open();
      stack.gatewayClient
        ..onFetchHistory = serve
        ..onSearch = findMessage
        ..syncedConversations = [
          for (final MapEntry(key: id, value: title) in _titles.entries)
            ChatConversationSummary(
              conversationId: id,
              title: title,
              latestMessageId: _newest,
              lastReadMessageId: _newest,
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
        ];
    });
    tearDown(() => stack.dispose());

    Future<void> launch(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: ChatShell(
            appearanceController: AppearanceController(
              repository: MemoryAppearanceRepository(),
            ),
            chatController: stack.controller,
            gateway: buildTestPairedGateway(),
            onCheckConnection: () {},
            onPairDifferentGateway: () {},
            onUnpair: () {},
          ),
        ),
      );
      await settleLiveStreams(tester);
    }

    Future<void> search(WidgetTester tester, String query) async {
      await tester.tap(find.byTooltip('Conversations'));
      await settleLiveStreams(tester);
      await tester.enterText(searchField, query);
      await tester.pump(messageSearchDelay);
      await settleLiveStreams(tester);
    }

    Future<void> openChat(WidgetTester tester, String title) async {
      await tester.tap(
        find.descendant(
          of: find.byType(ConversationsScreen),
          matching: find.text(title),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      await settleLiveStreams(tester);
    }

    Future<void> scrollDown(WidgetTester tester) async {
      await tester.drag(_history, const Offset(0, -600));
      await settleLiveStreams(tester, settleAnimations: false);
    }

    testWidgets('should show a match 2,400 messages back by loading and laying '
        'out only its surroundings', (tester) async {
      await launch(tester);
      await search(tester, 'message 100');
      servedMessages = 0;
      final built = <String>{};
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget case ApolloMarkdownBody(:final data)) {
          built.add(data);
        }
      };

      await openChat(tester, 'Lease renewal');
      debugOnRebuildDirtyWidget = null;

      final top = _messagesOnScreen(tester)[100];
      expect(top, isNotNull);
      expect(top, inInclusiveRange(60, 200));
      expect(servedMessages, inInclusiveRange(50, 100));
      expect(built.length, inInclusiveRange(1, 50));
    });

    testWidgets('should show every message once and in order down to the '
        'newest, then stream a reply', (tester) async {
      await launch(tester);
      await search(tester, 'message 2300');
      await openChat(tester, 'Lease renewal');
      stack.gatewayClient.historyRequests.clear();

      final seen = _messagesOnScreen(tester).keys.toList();
      for (var i = 0; i < 100 && _jumpButton.evaluate().isNotEmpty; i++) {
        await scrollDown(tester);
        seen.addAll(
          _messagesOnScreen(tester).keys.where((id) => !seen.contains(id)),
        );
      }

      expect(seen, _ids(seen.first, _newest));
      expect(
        [
          for (final request in stack.gatewayClient.historyRequests)
            if (request.afterId case final after?) (after, request.limit),
        ],
        [(2325, 50), (2375, 50), (2425, 50), (2475, 50)],
      );

      final now = stack.clock.now();
      void stream(String delta) => stack.gatewayClient.emitEvent(
        ChatDeltaEvent(conversationId: 'lease', delta: delta, timestamp: now),
      );
      void turn(ChatTurnStatus status) => stack.gatewayClient.emitEvent(
        ChatTurnEvent(conversationId: 'lease', status: status, timestamp: now),
      );
      turn(ChatTurnStatus.started);
      stream('Your lease');
      await settleLiveStreams(tester, settleAnimations: false);
      expect(
        find.text('Your lease', findRichText: true).hitTestable(),
        findsOneWidget,
      );

      stream(' ends in June.');
      await settleLiveStreams(tester, settleAnimations: false);
      final reply = find.text('Your lease ends in June.', findRichText: true);
      expect(reply.hitTestable(), findsOneWidget);

      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'lease',
            serverMessageId: _newest + 1,
            role: ChatMessageRole.assistant,
            content: 'Your lease ends in June.',
            createdAt: now,
          ),
        ),
      );
      turn(ChatTurnStatus.finished);
      await settleLiveStreams(tester);
      expect(reply.hitTestable(), findsOneWidget);
      expect(_messagesOnScreen(tester), contains(_newest));
    });

    testWidgets('should go to the newest message and show what was sent from '
        'the composer', (tester) async {
      await launch(tester);
      await search(tester, 'message 100');
      await openChat(tester, 'Lease renewal');

      await tester.enterText(input, 'Can I renew early?');
      await tester.pump();
      expect(_messagesOnScreen(tester), contains(100));
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);
      await settleLiveStreams(tester, settleAnimations: false);

      final sent = find.descendant(
        of: _history,
        matching: find.text('Can I renew early?', findRichText: true),
      );
      final newest = _messagesOnScreen(tester);
      expect(sent.hitTestable(), findsOneWidget);
      expect(newest.keys.last, _newest);
      expect(tester.getTopLeft(sent).dy, greaterThan(newest[_newest]!));
      expect(_jumpButton, findsNothing);
      expect(
        [
          for (final sent in stack.gatewayClient.sentMessages)
            (sent.conversationId, sent.text),
        ],
        [('lease', 'Can I renew early?')],
      );
    });

    testWidgets('should keep the text through a lost connection and scroll on '
        'once it is back', (tester) async {
      await launch(tester);
      await search(tester, 'message 100');
      await openChat(tester, 'Lease renewal');
      final before = _messagesOnScreen(tester);

      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await settleLiveStreams(tester);
      expect(stack.controller.connectionSnapshot.isConnected, isFalse);
      expect(_messagesOnScreen(tester), containsPair(100, before[100]));
      for (var i = 0; i < 6; i++) {
        await scrollDown(tester);
      }
      await settleLiveStreams(tester);
      final atEnd = _messagesOnScreen(tester);
      expect(atEnd.keys.last, 125);

      stack.delayScheduler.fireNext();
      await settleLiveStreams(tester);
      expect(stack.controller.connectionSnapshot.isConnected, isTrue);
      expect(_messagesOnScreen(tester), containsPair(125, atEnd[125]));

      final seen = _messagesOnScreen(tester).keys.toList();
      for (var i = 0; i < 40 && seen.last < 160; i++) {
        await scrollDown(tester);
        seen.addAll(
          _messagesOnScreen(tester).keys.where((id) => !seen.contains(id)),
        );
      }
      expect(seen.last, greaterThanOrEqualTo(160));
      expect(seen, _ids(seen.first, seen.last));
    });

    testWidgets('should be at the newest message after a visit to another '
        'chat', (tester) async {
      await tester.runAsync(
        () => stack.localStore.recordHistoryBatch([
          for (final id in _ids(1, _newest)) _message('lease', id),
        ]),
      );
      await launch(tester);
      await search(tester, 'message 100');
      await openChat(tester, 'Lease renewal');
      await scrollDown(tester);
      await settleLiveStreams(tester);
      expect(_messagesOnScreen(tester).keys.last, lessThan(_newest));

      await search(tester, '');
      await openChat(tester, 'Gym membership');
      expect(stack.controller.activeConversationId, 'gym');
      await search(tester, '');
      await openChat(tester, 'Lease renewal');

      expect(stack.controller.activeConversationId, 'lease');
      expect(_messagesOnScreen(tester).keys.last, _newest);
      expect(_jumpButton, findsNothing);
    });
  });
}
