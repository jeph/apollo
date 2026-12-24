import 'dart:async';
import 'dart:ui' as ui;

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/message_search_controller.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

Widget _buildShell({
  required TestChatStack stack,
  ThemeData? theme,
  VoidCallback? onPairDifferentGateway,
  VoidCallback? onUnpair,
}) {
  final appearanceController = AppearanceController(
    repository: MemoryAppearanceRepository(),
  );
  return AmbientScope(
    child: MaterialApp(
      theme: theme ?? ApolloTheme.dark(),
      home: ChatShell(
        appearanceController: appearanceController,
        chatController: stack.controller,
        gateway: buildTestPairedGateway(),
        onCheckConnection: () {},
        onPairDifferentGateway: onPairDifferentGateway ?? () {},
        onUnpair: onUnpair ?? () {},
      ),
    ),
  );
}

void main() {
  group('Message search', () {
    late TestChatStack stack;
    final field = find.descendant(
      of: find.byType(ConversationsScreen),
      matching: find.byType(TextField),
    );

    setUp(() async {
      usePhoneSize();
      stack = await TestChatStack.open();
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        for (final (id, title, preview) in [
          ('lease', 'Lease renewal', 'Anything else?'),
          ('gym', 'Gym membership', 'See you there'),
          ('notice', 'Notice board', 'Pinned'),
        ])
          ChatConversationSummary(
            conversationId: id,
            title: title,
            latestMessageId: 200,
            latestMessagePreview: preview,
            createdAt: now,
            updatedAt: now,
          ),
      ];
      stack.gatewayClient
        ..onFetchHistory = (request) async {
          final before = request.beforeId ?? 201;
          final first = before - request.limit! < 1
              ? 1
              : before - request.limit!;
          return ChatHistoryPage(
            conversationId: request.conversationId,
            unchanged: false,
            messages: [
              for (var id = first; id < before; id++)
                IncomingChatMessage(
                  conversationId: request.conversationId,
                  serverMessageId: id,
                  role: id.isEven
                      ? ChatMessageRole.assistant
                      : ChatMessageRole.user,
                  content: 'Message $id ${'words ' * (id % 40)}',
                  createdAt: now.subtract(Duration(minutes: 200 - id)),
                ),
            ],
            hasMore: first > 1,
            fingerprint: 'v2:$first',
          );
        }
        ..onSearch = (query, beforeId) => (
          hasMore: false,
          matches: [
            MessageMatch(
              conversationId: 'gym',
              messageId: 40,
              role: ChatMessageRole.user,
              sentAt: now.subtract(const Duration(days: 40)),
              matchCount: 1,
              snippet: const [
                SnippetPart('They want **two months** '),
                SnippetPart('notice', isMatch: true),
              ],
            ),
            MessageMatch(
              conversationId: 'lease',
              messageId: 60,
              role: ChatMessageRole.assistant,
              sentAt: now.subtract(const Duration(days: 60)),
              matchCount: 3,
              snippet: const [
                SnippetPart('Your '),
                SnippetPart('notice', isMatch: true),
                SnippetPart(' period is 60 days'),
              ],
            ),
            MessageMatch(
              conversationId: 'not-synced-yet',
              messageId: 1,
              role: ChatMessageRole.user,
              sentAt: now,
              matchCount: 1,
              snippet: const [SnippetPart('notice', isMatch: true)],
            ),
          ],
        );
    });
    tearDown(() => stack.dispose());

    Future<void> openList(WidgetTester tester) async {
      await tester.pumpWidget(_buildShell(stack: stack));
      await settleLiveStreams(tester);
      await tester.tap(find.byTooltip('Conversations'));
      await settleLiveStreams(tester);
    }

    Future<void> search(WidgetTester tester, String query) async {
      await tester.enterText(field, query);
      await tester.pump(messageSearchDelay);
      await settleLiveStreams(tester);
    }

    testWidgets('should list title matches, then message matches', (
      tester,
    ) async {
      await openList(tester);
      await search(tester, 'notice');

      final rows = [
        'Notice board',
        'Messages',
        'Gym membership',
        'You: They want two months notice',
        'Lease renewal',
        'Your notice period is 60 days',
        '2 more in this chat',
      ];
      final tops = [
        for (final text in rows)
          tester.getTopLeft(find.text(text, findRichText: true)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(find.textContaining('may be missing'), findsNothing);
    });

    testWidgets('should open a result at its message', (tester) async {
      await openList(tester);
      await search(tester, 'notice');
      await tester.tap(find.text('Lease renewal'));
      await settleLiveStreams(tester, settleAnimations: false);
      await settleLiveStreams(tester);

      final target = find.textContaining('Message 60 ', findRichText: true);
      expect(stack.controller.activeConversationId, 'lease');
      expect(target.hitTestable(), findsWidgets);
      expect(tester.getTopLeft(target.first).dy, inInclusiveRange(60, 200));
    });

    testWidgets('should return to the message when picked again', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 844);
      await tester.pumpWidget(_buildShell(stack: stack));
      await settleLiveStreams(tester);
      await search(tester, 'notice');
      final row = find.byKey(const ValueKey('conversation-row-lease'));
      final target = find.textContaining('Message 60 ', findRichText: true);
      await tester.tap(row);
      await settleLiveStreams(tester);
      await settleLiveStreams(tester);
      final opened = tester.getTopLeft(target.first);
      await tester.tap(find.byTooltip('Jump to bottom'));
      await settleLiveStreams(tester);
      expect(target.hitTestable(), findsNothing);

      await tester.tap(row);
      await settleLiveStreams(tester);

      expect(tester.getTopLeft(target.first), opened);
    });

    testWidgets('should say when only this device was searched', (
      tester,
    ) async {
      await openList(tester);
      await tester.runAsync(
        () => stack.messages.upsert(
          IncomingChatMessage(
            conversationId: 'gym',
            serverMessageId: 201,
            role: ChatMessageRole.user,
            content: 'Cancel with notice',
            createdAt: stack.clock.now(),
          ),
        ),
      );
      await tester.runAsync(stack.gatewayClient.disconnect);
      await settleLiveStreams(tester);
      await search(tester, 'cancel');

      expect(
        find.text('Hermes is offline. Older messages may be missing.'),
        findsOneWidget,
      );
      expect(find.text('Messages on this device'), findsOneWidget);
      expect(
        find.text('You: Cancel with notice', findRichText: true),
        findsOneWidget,
      );

      await search(tester, 'zebra');
      expect(find.text('No matching conversations'), findsOneWidget);
      expect(
        find.text('Hermes is offline. Older messages may be missing.'),
        findsOneWidget,
      );
    });

    testWidgets('should load older matches while scrolling and retry a failed '
        'page', (tester) async {
      final now = stack.clock.now();
      stack.gatewayClient
        ..syncedConversations = [
          for (var id = 1; id <= 120; id++)
            ChatConversationSummary(
              conversationId: 'chat-$id',
              title: 'Chat $id',
              latestMessageId: id,
              createdAt: now,
              updatedAt: now,
            ),
        ]
        ..onSearch = (query, beforeId) {
          final newest = (beforeId ?? 121) - 1;
          final oldest = newest > 50 ? newest - 49 : 1;
          return (
            hasMore: oldest > 1,
            matches: [
              for (var id = newest; id >= oldest; id--)
                MessageMatch(
                  conversationId: 'chat-$id',
                  messageId: id,
                  role: ChatMessageRole.assistant,
                  sentAt: now,
                  matchCount: 1,
                  snippet: [
                    const SnippetPart('needle', isMatch: true),
                    SnippetPart(' $id'),
                  ],
                ),
            ],
          );
        };
      await openList(tester);
      await search(tester, 'needle');
      final list = find.byType(CustomScrollView);
      Future<void> scrollTo(Finder target) async {
        for (var i = 0; i < 40 && target.evaluate().isEmpty; i++) {
          await tester.drag(list, const Offset(0, -700));
          await settleLiveStreams(tester, settleAnimations: false);
        }
      }

      expect(stack.gatewayClient.searchQueries, [('needle', null)]);
      await scrollTo(find.text('Chat 60'));
      expect(stack.gatewayClient.searchQueries.last, ('needle', 71));

      stack.gatewayClient.searchError = const ChatGatewayUnavailableException(
        'Relay closed',
      );
      await scrollTo(find.text('Try again'));
      expect(find.text("Couldn't load more results."), findsOneWidget);
      expect(find.text('Chat 21'), findsOneWidget);

      stack.gatewayClient.searchError = null;
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await settleLiveStreams(tester, settleAnimations: false);
      await scrollTo(find.text('Chat 1'));
      expect(find.text('Chat 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Searching'), findsNothing);
      expect(stack.gatewayClient.searchQueries, hasLength(4));

      stack.gatewayClient.searchQueries.clear();
      await tester.enterText(field, 'needle 1');
      await tester.pump();
      expect(find.text('Chat 120'), findsOneWidget);
    });

    testWidgets('should keep loading when the query changes mid-page', (
      tester,
    ) async {
      final unansweredPage = Completer<MessageMatchPage>();
      stack.gatewayClient.onSearch = (query, beforeId) {
        if (beforeId == null) {
          return (
            hasMore: true,
            matches: [
              MessageMatch(
                conversationId: 'lease',
                messageId: 100,
                role: ChatMessageRole.assistant,
                sentAt: stack.clock.now(),
                matchCount: 1,
                snippet: const [SnippetPart('zebra', isMatch: true)],
              ),
            ],
          );
        }
        if (query == 'zebr') return unansweredPage.future;
        return (matches: const <MessageMatch>[], hasMore: false);
      };
      await openList(tester);
      for (final query in ['zebr', 'zebra']) {
        await tester.enterText(field, query);
        await tester.pump(messageSearchDelay);
        await settleLiveStreams(tester, settleAnimations: false);
        expect(stack.gatewayClient.searchQueries.last, (query, 100));
      }

      expect(find.bySemanticsLabel('Searching'), findsNothing);
    });

    testWidgets('should not claim there are no matches while searching', (
      tester,
    ) async {
      stack.gatewayClient.onSearch = (_, _) =>
          (matches: const <MessageMatch>[], hasMore: false);
      await openList(tester);
      await tester.enterText(field, 'zebra');
      await tester.pump();
      expect(find.text('No matching conversations'), findsNothing);

      await tester.pump(messageSearchDelay);
      await settleLiveStreams(tester);
      expect(find.text('No matching conversations'), findsOneWidget);
    });
  });

  group('Chat navigation and resizing', () {
    late TestChatStack stack;
    final halfTransition = ChatWorkspace.sidebarDuration ~/ 2;
    final list = find.byType(ConversationsScreen);
    final input = find.byKey(const ValueKey('chat-composer-input'));
    setUp(() async {
      stack = await TestChatStack.open();
    });
    tearDown(() => stack.dispose());

    const second = Duration(seconds: 1);

    Future<void> launch(
      WidgetTester tester,
      Size size, {
      ThemeData? theme,
    }) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildShell(stack: stack, theme: theme));
      await settleLiveStreams(tester);
    }

    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await settleLiveStreams(tester);
    }

    Future<void> tap(WidgetTester tester, Finder target) async {
      await tester.tap(target);
      await settleLiveStreams(tester);
    }

    void seedThreads() {
      stack.gatewayClient.syncedConversations = [
        for (final title in ['Dinner plans', 'Lease renewal'])
          ChatConversationSummary(
            conversationId: title.split(' ').first,
            title: title,
            titleSource: ChatConversationTitleSource.user,
            latestMessageId: 1,
            createdAt: stack.clock.now(),
            updatedAt: stack.clock.now(),
          ),
      ];
    }

    void startTurn(String id) {
      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: id,
          status: ChatTurnStatus.started,
          timestamp: stack.clock.now(),
        ),
      );
    }

    testWidgets('should rank exact hits above typos in titles and previews', (
      tester,
    ) async {
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        for (final (id, title, preview, minutes) in [
          ('new', 'Something new', 'Book a table', 10),
          ('shopping', 'Shopping', 'Buy somthing fresh.', 5),
          ('weekend', 'Weekend', 'Check the forecast.', 1),
        ])
          ChatConversationSummary(
            conversationId: id,
            title: title,
            latestMessageId: 1,
            latestMessagePreview: preview,
            createdAt: now.subtract(Duration(minutes: minutes)),
            updatedAt: now.subtract(Duration(minutes: minutes)),
          ),
      ];
      await launch(tester, const Size(390, 844));
      await tap(tester, find.byTooltip('Conversations'));
      final search = find.descendant(
        of: list,
        matching: find.byType(TextField),
      );

      await tester.enterText(search, 'something');
      await tester.pump();

      expect(find.text('Weekend'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Something new')).dy,
        lessThan(tester.getTopLeft(find.text('Shopping')).dy),
      );

      await tester.enterText(search, 'soemthing new');
      await tester.pump();
      expect(find.text('Shopping'), findsNothing);
      await tap(tester, find.text('Something new'));
      expect(stack.controller.activeConversationId, 'new');
    });

    testWidgets('should show synced previews before opening either chat', (
      tester,
    ) async {
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        ChatConversationSummary(
          conversationId: 'dinner',
          title: 'Dinner plans',
          latestMessageId: 5,
          latestMessagePreview: 'Table for two at seven.',
          createdAt: now,
          updatedAt: now,
        ),
        ChatConversationSummary(
          conversationId: 'trains',
          title: 'Tokyo trip',
          latestMessageId: 9,
          latestMessagePreview: 'Meet at 新宿駅.',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      await launch(tester, const Size(1200, 800));

      expect(find.text('Table for two at seven.'), findsOneWidget);
      expect(find.text('Meet at 新宿駅.'), findsOneWidget);
      expect(stack.gatewayClient.historyRequests, isEmpty);
    });

    for (final width in [390.0, 1200.0]) {
      testWidgets(
        'should open the chat from a preview link and the URL from the '
        'reply at width $width',
        (tester) async {
          const url = 'https://example.org/pleco?lang=zh&platform=android';
          const message = '[Pleco]($url) is available.';
          final opened = <Uri>[];
          final now = stack.clock.now();
          await tester.runAsync(
            () => stack.localStore.recordHistoryBatch([
              IncomingChatMessage(
                conversationId: 'dictionary',
                serverMessageId: 5,
                role: ChatMessageRole.assistant,
                content: message,
                createdAt: now,
              ),
            ]),
          );
          stack.gatewayClient.syncedConversations = [
            ChatConversationSummary(
              conversationId: 'dictionary',
              title: 'Android dictionaries',
              latestMessageId: 5,
              latestMessagePreview: message,
              createdAt: now,
              updatedAt: now,
            ),
          ];
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = Size(width, 844);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            ExternalLinks(
              launch: (uri) async {
                opened.add(uri);
                return true;
              },
              child: _buildShell(stack: stack),
            ),
          );
          await settleLiveStreams(tester);
          if (width == 390) await tap(tester, find.byTooltip('Conversations'));
          final preview = find.descendant(
            of: list,
            matching: find.text('Pleco is available.'),
          );
          final label = tester.widget<Text>(preview);
          final linkColors = <Color>[];
          label.textSpan!.visitChildren((span) {
            if (span.style?.color case final color?) linkColors.add(color);
            return true;
          });
          expect(linkColors, [ApolloColors.mocha.accent]);

          await tester.tapAt(tester.getTopLeft(preview) + const Offset(8, 10));
          await settleLiveStreams(tester);
          expect(stack.controller.activeConversationId, 'dictionary');
          expect(opened, isEmpty);

          await tester.tapAt(
            tester.getTopLeft(find.byType(ApolloMarkdownBody)) +
                const Offset(8, 10),
          );
          await settleLiveStreams(tester);
          expect(opened, [Uri.parse(url)]);
        },
      );
    }

    testWidgets('should show readable previews when Markdown is cut short', (
      tester,
    ) async {
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        for (final (id, message) in [
          ('link', 'Yes! [Pleco](https://example.org/${'a' * 180})'),
          ('bold', '**Yes, ${'好' * 180}**'),
          ('literal', '2 * 3 and file_name.txt [draft]'),
          ('image', '- ![Beach](https://example.org/beach.png) **today**'),
        ])
          ChatConversationSummary(
            conversationId: id,
            title: id,
            latestMessageId: 1,
            latestMessagePreview: deriveMessagePreview(message),
            createdAt: now,
            updatedAt: now,
          ),
      ];
      await launch(tester, const Size(1200, 800));

      expect(find.text('Yes! Pleco…'), findsOneWidget);
      expect(find.text('Yes, ${'好' * 152}…'), findsOneWidget);
      expect(find.text('2 * 3 and file_name.txt [draft]'), findsOneWidget);
      expect(find.text('• Beach today'), findsOneWidget);
      expect(stack.gatewayClient.historyRequests, isEmpty);
    });

    testWidgets(
      'should format partial labels and emphasis as a reply streams',
      (tester) async {
        seedThreads();
        await launch(tester, const Size(1200, 800));
        startTurn('Dinner');
        Future<void> append(String text) async {
          stack.gatewayClient.emitEvent(
            ChatDeltaEvent(
              conversationId: 'Dinner',
              delta: text,
              timestamp: stack.clock.now(),
            ),
          );
          await settleLiveStreams(tester, settleAnimations: false);
        }

        await append('Try [Via Tessa');
        expect(find.text('Try Via Tessa'), findsOneWidget);
        await append('](https://example.org');
        expect(find.text('Try Via Tessa'), findsOneWidget);
        await append(') at **seven');
        expect(find.text('Try Via Tessa at seven'), findsOneWidget);
        await append('** tonight.');
        expect(find.text('Try Via Tessa at seven tonight.'), findsOneWidget);
      },
    );

    testWidgets(
      'should remember each reading position across chats and new replies',
      (tester) async {
        final time = stack.clock.now();
        IncomingChatMessage line(String chat, int id) => IncomingChatMessage(
          conversationId: chat,
          serverMessageId: id,
          role: ChatMessageRole.user,
          content: '$chat item $id',
          createdAt: time.add(Duration(minutes: id)),
        );
        await tester.runAsync(
          () => stack.localStore.recordHistoryBatch([
            for (var id = 1; id <= 50; id++) line('Dinner', id),
            for (var id = 51; id <= 100; id++) line('Lease', id),
          ]),
        );
        seedThreads();
        await launch(tester, const Size(390, 844));
        final history = find.byType(CustomScrollView);
        final jump = find.byTooltip('Jump to bottom');
        await tap(tester, find.text('Dinner plans'));
        expect(jump, findsNothing);
        await tester.drag(history, const Offset(0, 1500));
        await tester.pumpAndSettle();
        final dinner = find.text('Dinner item 22').hitTestable();
        final dinnerPosition = tester.getTopLeft(dinner);
        await tap(tester, find.byTooltip('Conversations'));
        await tap(tester, find.text('Lease renewal'));
        expect(jump, findsNothing);
        expect(find.text('Lease item 100').hitTestable(), findsOneWidget);
        await tester.drag(history, const Offset(0, 260));
        await tester.pumpAndSettle();
        final lease = find.text('Lease item 92').hitTestable();
        final leasePosition = tester.getTopLeft(lease);
        await tester.runAsync(
          () => stack.localStore.recordHistoryBatch([line('Dinner', 101)]),
        );

        await back(tester);
        expect(tester.getTopLeft(dinner), dinnerPosition);
        final scroll = tester.widget<CustomScrollView>(history).controller!;
        final start = scroll.offset;
        await tester.tap(jump);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(scroll.offset, inExclusiveRange(0, start));
        await tester.pump(const Duration(milliseconds: 170));
        expect(scroll.offset, 0);
        expect(find.text('Dinner item 101').hitTestable(), findsOneWidget);
        expect(jump, findsNothing);
        await tap(tester, find.byTooltip('Conversations'));
        await tap(tester, find.text('Lease renewal'));
        expect(tester.getTopLeft(lease), leasePosition);
        expect(jump, findsOneWidget);
        await back(tester);
        expect(find.text('Dinner item 101').hitTestable(), findsOneWidget);
        expect(jump, findsNothing);
      },
    );

    testWidgets(
      'should switch between chat, list and background without reconnecting',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        seedThreads();
        await launch(tester, const Size(390, 844));
        await tap(tester, find.text('Dinner plans'));
        final client = stack.gatewayClient;
        startTurn('Dinner');
        startTurn('Lease');
        await settleLiveStreams(tester, settleAnimations: false);
        expect(client.visibleConversation, 'Dinner');
        expect(client.previews, isEmpty);
        await tester.tap(find.byTooltip('Conversations'));
        await settleLiveStreams(tester, settleAnimations: false);
        expect(client.visibleConversation, isNull);
        expect(client.previews, {'Dinner', 'Lease'});
        await tester.tap(find.text('Lease renewal'));
        await settleLiveStreams(tester, settleAnimations: false);
        expect(client.visibleConversation, 'Lease');
        expect(client.previews, isEmpty);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(client.visibleConversation, isNull);
        expect(client.previews, isEmpty);
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(client.visibleConversation, isNull);
        expect(client.connectionState, ChatGatewayConnectionState.connected);
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(client.visibleConversation, 'Lease');
      },
    );

    testWidgets(
      'should keep the chat visible while a sheet covers part of it',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        seedThreads();
        await launch(tester, const Size(390, 844));
        await tap(tester, find.text('Dinner plans'));
        final client = stack.gatewayClient;
        expect(client.visibleConversation, 'Dinner');

        final sheet = showModalBottomSheet<void>(
          context: tester.element(input),
          builder: (_) => const Text('Step detail'),
        );
        await settleLiveStreams(tester);
        expect(find.text('Step detail'), findsOneWidget);
        expect(client.visibleConversation, 'Dinner');

        await back(tester);
        await sheet;
        expect(find.text('Step detail'), findsNothing);
        expect(client.visibleConversation, 'Dinner');
      },
    );

    testWidgets('should preview only working rows in the split viewport', (
      tester,
    ) async {
      final client = stack.gatewayClient
        ..syncedConversations = [
          for (var i = 0; i < 25; i++)
            ChatConversationSummary(
              conversationId: 'row-$i',
              title: 'Chat $i',
              titleSource: ChatConversationTitleSource.user,
              latestMessageId: 1,
              createdAt: stack.clock.now(),
              updatedAt: stack.clock.now().subtract(Duration(minutes: i)),
            ),
        ];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester, const Size(1200, 700));
      await tap(tester, find.byKey(const ValueKey('conversation-row-row-0')));
      for (final id in ['row-0', 'row-1', 'row-24']) {
        client.emitEvent(
          ChatTurnEvent(
            conversationId: id,
            status: ChatTurnStatus.started,
            timestamp: stack.clock.now(),
          ),
        );
      }
      await settleLiveStreams(tester, settleAnimations: false);
      expect(client.visibleConversation, 'row-0');
      expect(client.previews, {'row-1'});
      await tester.drag(
        find.byKey(const ValueKey('conversation-row-row-1')),
        const Offset(0, -1800),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(client.previews, {'row-24'});
      expect(client.visibleConversation, 'row-0');
    });

    const desktop = TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    });

    testWidgets(
      'should show conversation emojis only in recent chats, distinguishing '
      'identical emojis by color',
      (tester) async {
        final now = stack.clock.now();
        stack.gatewayClient.syncedConversations = [
          for (final id in ['trip-1', 'trip-2'])
            ChatConversationSummary(
              conversationId: id,
              title: 'Travel plans',
              emoji: '🗺️',
              latestMessageId: 1,
              createdAt: now,
              updatedAt: now,
            ),
        ];
        await launch(tester, const Size(1440, 800));
        final recentAvatars = find.descendant(
          of: find.byType(NewConversationScreen),
          matching: find.byType(ConversationAvatar),
        );
        final discs = find.descendant(
          of: recentAvatars,
          matching: find.byType(Container),
        );
        final recentColors = [
          for (final disc in tester.widgetList<Container>(discs))
            (disc.decoration! as BoxDecoration).color,
        ];

        expect(
          find.descendant(of: list, matching: find.text('🗺️')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(NewConversationScreen),
            matching: find.text('🗺️'),
          ),
          findsNWidgets(2),
        );
        expect(
          recentColors,
          unorderedEquals([
            conversationColorFor('trip-1'),
            conversationColorFor('trip-2'),
          ]),
        );
        expect(recentColors.first, isNot(recentColors.last));
      },
      variant: desktop,
    );

    Future<void> launchDesktop(WidgetTester tester, {ThemeData? theme}) async {
      void resume() {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }

      resume();
      addTearDown(resume);
      seedThreads();
      await launch(tester, const Size(1440, 800), theme: theme);
    }

    for (final brightness in Brightness.values) {
      testWidgets(
        'should run the spinners and the Thinking label together, and rest '
        'them while the ${brightness.name} window has no focus',
        (tester) async {
          await launchDesktop(
            tester,
            theme: brightness == Brightness.dark
                ? ApolloTheme.dark()
                : ApolloTheme.light(),
          );
          await tap(
            tester,
            find.byKey(const ValueKey('conversation-row-Dinner')),
          );
          startTurn('Dinner');
          startTurn('Lease');
          await settleLiveStreams(tester, settleAnimations: false);
          FocusManager.instance.primaryFocus?.unfocus();
          await countFrames(tester, second);
          final spinners = find.byType(CircularProgressIndicator);
          expect(spinners.hitTestable(), findsNWidgets(2));
          expect(find.text('Thinking').hitTestable(), findsOneWidget);
          expect(await countFrames(tester, second), closeTo(12, 1));

          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
          expect(await countFrames(tester, second), 0);
          expect(spinners.hitTestable(), findsNWidgets(2));

          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
          expect(await countFrames(tester, second), closeTo(12, 1));
        },
        variant: desktop,
      );
    }

    testWidgets(
      'should show a new step in full while the window has no focus',
      (tester) async {
        await launchDesktop(tester);
        await tap(
          tester,
          find.byKey(const ValueKey('conversation-row-Dinner')),
        );
        startTurn('Dinner');
        await settleLiveStreams(tester, settleAnimations: false);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        stack.gatewayClient.emitEvent(
          ChatStepEvent(
            conversationId: 'Dinner',
            step: ActivityStep(
              stepId: 'search',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.running,
              timestamp: stack.clock.now(),
              toolName: 'web_search',
              arguments: '{"query":"pasta"}',
            ),
          ),
        );
        await settleLiveStreams(tester, settleAnimations: false);
        await countFrames(tester, second);

        final line = find.byKey(const ValueKey('live-activity-line'));
        final step = find.descendant(
          of: line,
          matching: find.text('Searching the web for pasta'),
        );
        expect(
          find.descendant(of: line, matching: find.text('Thinking')),
          findsNothing,
        );
        expect(
          tester
              .widgetList<FadeTransition>(
                find.descendant(
                  of: line,
                  matching: find.ancestor(
                    of: step,
                    matching: find.byType(FadeTransition),
                  ),
                ),
              )
              .first
              .opacity
              .value,
          1,
        );
      },
      variant: desktop,
    );

    testWidgets('should repaint no text of the list or the chat while the '
        'spinners turn and the label pulses', (tester) async {
      seedThreads();
      await launch(tester, const Size(1200, 800));
      await tap(tester, find.byKey(const ValueKey('conversation-row-Dinner')));
      startTurn('Dinner');
      startTurn('Lease');
      await settleLiveStreams(tester, settleAnimations: false);
      final painted = <RenderObject>[];
      debugOnProfilePaint = painted.add;
      addTearDown(() => debugOnProfilePaint = null);

      await countFrames(tester, second);
      debugOnProfilePaint = null;

      expect(painted.whereType<RenderCustomPaint>(), isNotEmpty);
      expect(painted.whereType<RenderParagraph>(), isEmpty);
    });

    testWidgets('should draw no more frames once a turn ends mid-pulse', (
      tester,
    ) async {
      seedThreads();
      await launch(tester, const Size(1200, 800));
      await tap(tester, find.byKey(const ValueKey('conversation-row-Dinner')));
      startTurn('Dinner');
      await settleLiveStreams(tester, settleAnimations: false);
      expect(await countFrames(tester, second), closeTo(12, 1));

      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: 'Dinner',
          status: ChatTurnStatus.finished,
          timestamp: stack.clock.now(),
        ),
      );
      await settleLiveStreams(tester);

      expect(find.text('Thinking'), findsNothing);
      expect(await countFrames(tester, second), 0);
    });

    testWidgets(
      'should stream the open chat and visible previews until the desktop '
      'window is hidden',
      (tester) async {
        await launchDesktop(tester);
        final binding = tester.binding;
        await tap(
          tester,
          find.byKey(const ValueKey('conversation-row-Dinner')),
        );
        final client = stack.gatewayClient;
        startTurn('Dinner');
        startTurn('Lease');
        await settleLiveStreams(tester, settleAnimations: false);

        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(client.visibleConversation, 'Dinner');
        expect(client.previews, {'Lease'});
        client.emitEvent(
          ChatDeltaEvent(
            conversationId: 'Dinner',
            delta: 'Table for two at seven',
            timestamp: stack.clock.now(),
          ),
        );
        await settleLiveStreams(tester, settleAnimations: false);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('streaming-reply')),
            matching: find.text('Table for two at seven', findRichText: true),
          ),
          findsOneWidget,
        );

        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await tester.pump();
        expect(client.visibleConversation, isNull);
        expect(client.previews, isEmpty);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(client.visibleConversation, 'Dinner');
        expect(client.previews, {'Lease'});
      },
      variant: desktop,
    );

    testWidgets('should animate a cached working row only while in view', (
      tester,
    ) async {
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        for (var i = 0; i < 24; i++)
          ChatConversationSummary(
            conversationId: 'thread-$i',
            title: 'Chat $i',
            latestMessageId: i + 1,
            createdAt: now,
            updatedAt: now.add(Duration(minutes: i)),
          ),
      ];
      await launch(tester, const Size(1000, 600));
      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: 'thread-23',
          status: ChatTurnStatus.started,
          timestamp: now,
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      final spinner = find.byType(
        CircularProgressIndicator,
        skipOffstage: false,
      );
      expect(spinner.hitTestable(), findsOneWidget);
      expect(await countFrames(tester, second), closeTo(12, 1));
      final scroll = Scrollable.of(tester.element(spinner)).position
        ..jumpTo(160);
      await tester.pump();
      await tester.pump(second);
      await tester.pump();
      expect(spinner, findsOneWidget);
      expect(spinner.hitTestable(), findsNothing);
      expect(await countFrames(tester, second), 0);
      scroll.jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('Working')), findsOneWidget);
      expect(await countFrames(tester, second), closeTo(12, 1));
    });

    testWidgets('should replace the unread dot while a chat is working', (
      tester,
    ) async {
      seedThreads();
      await launch(tester, const Size(1200, 800));
      final working = find.bySemanticsLabel(RegExp('Working'));
      final unread = find.bySemanticsLabel(
        RegExp('Lease renewal.*Unread', dotAll: true),
      );
      expect(unread, findsOneWidget);
      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: 'Lease',
          status: ChatTurnStatus.started,
          timestamp: stack.clock.now(),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);

      expect(working, findsOneWidget);
      expect(unread, findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('conversation-row-Lease')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: 'Lease',
          status: ChatTurnStatus.finished,
          timestamp: stack.clock.now(),
        ),
      );
      await settleLiveStreams(tester);

      expect(working, findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(unread, findsOneWidget);
    });

    testWidgets('should unwind Settings and a sliding phone menu before chat', (
      tester,
    ) async {
      await launch(tester, const Size(390, 844));
      await tester.enterText(input, 'Draft · 東京');
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pump();
      await tester.pump(halfTransition);
      expect(tester.getRect(list).left, inExclusiveRange(-390, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(list), const Rect.fromLTWH(0, 0, 390, 844));
      expect(input, findsNothing);
      expect(find.byTooltip('Collapse sidebar'), findsNothing);
      await tester.enterText(find.byType(TextField), 'My search');
      await tap(tester, find.byTooltip('Settings'));
      expect(find.text('Settings'), findsOneWidget);
      await back(tester);
      expect(find.text('My search'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(halfTransition);
      expect(tester.getRect(list).left, inExclusiveRange(-390, 0));
      await tester.pumpAndSettle();
      expect(find.text('Draft · 東京'), findsOneWidget);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
        isFalse,
      );
    });

    testWidgets('should slide a reopened chat in and slide it off on Back', (
      tester,
    ) async {
      seedThreads();
      await launch(tester, const Size(390, 844));
      await tap(tester, find.text('Dinner plans'));
      await tap(tester, find.byTooltip('Conversations'));
      await tap(tester, find.text('Lease renewal'));
      final menu = find.byTooltip('Conversations');
      final newChat = find.descendant(
        of: find.byType(ChatShell),
        matching: find.byTooltip('New conversation'),
      );
      final menuRect = tester.getRect(menu);
      final newChatRect = tester.getRect(newChat);
      await tap(tester, menu);
      await tester.tap(find.text('Dinner plans'));
      await tester.pump();
      await tester.pump(halfTransition);

      final dinner = find.byKey(const ValueKey<Object?>('Dinner'));
      final lease = find.byKey(const ValueKey<Object?>('Lease'));
      expect(tester.getRect(dinner).left, inExclusiveRange(0, 390));
      expect(tester.getRect(lease).left, inExclusiveRange(-390, 0));
      expect(tester.getRect(menu), menuRect);
      expect(tester.getRect(newChat), newChatRect);
      await settleLiveStreams(tester);
      expect(tester.getRect(dinner).left, 0);
      expect(lease, findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(halfTransition);
      expect(tester.getRect(dinner).left, inExclusiveRange(0, 390));
      expect(tester.getRect(lease).left, inExclusiveRange(-390, 0));
      expect(tester.getRect(menu), menuRect);
      expect(tester.getRect(newChat), newChatRect);
      await settleLiveStreams(tester);
      expect(tester.getRect(lease).left, 0);
      expect(dinner, findsNothing);
    });

    testWidgets('should reverse an unfinished push when Back is pressed', (
      tester,
    ) async {
      seedThreads();
      await launch(tester, const Size(390, 844));
      await tester.enterText(input, 'Draft · 東京');
      await tester.tap(find.text('Dinner plans'));
      await tester.pump();
      await tester.pump(halfTransition);
      final dinner = find.byKey(const ValueKey<Object?>('Dinner'));
      final offset = tester.getRect(dinner).left;
      expect(offset, inExclusiveRange(0, 390));

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(tester.getRect(dinner).left, closeTo(offset, 1));
      await tester.pump(halfTransition ~/ 2);
      expect(tester.getRect(dinner).left, greaterThan(offset));
      await settleLiveStreams(tester);
      expect(dinner, findsNothing);
      expect(find.text('Draft · 東京'), findsOneWidget);
    });

    testWidgets('should switch instantly when animations are disabled', (
      tester,
    ) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      seedThreads();
      await launch(tester, const Size(390, 844));
      await tester.tap(find.text('Dinner plans'));
      await tester.pump();
      expect(find.text('Ask anything'), findsNothing);
      expect(tester.getCenter(input).dx, inExclusiveRange(0, 390));
      await settleLiveStreams(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Ask anything'), findsOneWidget);
      expect(input, findsOneWidget);
      await settleLiveStreams(tester);
    });

    testWidgets('should dismiss the phone menu without changing chats', (
      tester,
    ) async {
      seedThreads();
      await launch(tester, const Size(320, 600));
      await tap(tester, find.text('Dinner plans'));
      await tester.enterText(input, 'Before 9');
      await tap(tester, find.byTooltip('Conversations'));
      await tap(tester, find.byTooltip('Close conversations'));
      expect(find.text('Before 9'), findsOneWidget);
      await back(tester);
      expect(find.text('Ask anything'), findsOneWidget);
    });

    testWidgets(
      'should restore each draft when popping new and switched chats',
      (tester) async {
        seedThreads();
        await launch(tester, const Size(390, 844));
        await tester.enterText(input, 'Original question');
        await tap(tester, find.text('Dinner plans'));
        await tester.enterText(input, 'At eight?\nOr nine?');
        await tap(tester, find.byTooltip('Conversations'));
        await tap(tester, find.text('Lease renewal'));
        await tester.enterText(input, 'Notice period');
        await tap(tester, find.byTooltip('New conversation'));
        expect(find.text('Notice period'), findsNothing);
        await tester.enterText(input, 'A separate question');
        await tester.pump();
        await tap(tester, find.byTooltip('Send message'));
        expect(find.text('Ask a follow-up'), findsOneWidget);
        await back(tester);
        expect(find.text('Notice period'), findsOneWidget);
        expect(find.text('Lease renewal'), findsOneWidget);
        Navigator.of(tester.element(input)).pop();
        await settleLiveStreams(tester);
        expect(find.text('At eight?\nOr nine?'), findsOneWidget);
        expect(find.text('Dinner plans'), findsOneWidget);
        await back(tester);
        expect(find.text('Original question'), findsOneWidget);
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
          isFalse,
        );
      },
    );

    testWidgets(
      'should preserve drafts across repeated new and reopened chats',
      (tester) async {
        seedThreads();
        await launch(tester, const Size(390, 844));
        await tester.enterText(input, 'First idea');
        await tap(tester, find.byTooltip('Conversations'));
        await tap(tester, find.byTooltip('New conversation'));
        expect(find.text('First idea'), findsNothing);
        await tap(tester, find.text('Dinner plans'));
        await tester.enterText(input, 'Four guests');
        await back(tester);
        expect(find.text('Four guests'), findsNothing);
        await tap(tester, find.text('Dinner plans'));
        expect(find.text('Four guests'), findsOneWidget);
        await back(tester);
        await back(tester);
        expect(find.text('First idea'), findsOneWidget);
      },
    );

    testWidgets(
      'should put collapse beside Apollo and expand beside the chat title',
      (tester) async {
        seedThreads();
        await launch(tester, const Size(1440, 900));
        final menu = find.byTooltip('Expand sidebar');
        final collapse = find.descendant(
          of: list,
          matching: find.byTooltip('Collapse sidebar'),
        );
        await tap(
          tester,
          find.byKey(const ValueKey('conversation-row-Dinner')),
        );
        final pane = find.ancestor(of: input, matching: find.byType(Scaffold));
        final newChat = find.byTooltip('New conversation');
        final title = find.descendant(
          of: pane,
          matching: find.text('Dinner plans'),
        );
        final composer = find.byType(ChatComposer);
        final right = tester.getCenter(newChat);
        final inset = 1440 - right.dx;

        void expectCentred() {
          final centre = closeTo(tester.getCenter(pane).dx, 0.01);
          expect(tester.getCenter(title).dx, centre);
          expect(tester.getCenter(composer).dx, centre);
          expect(tester.getCenter(newChat), right);
        }

        expectCentred();
        expect(menu, findsNothing);
        expect(find.byTooltip('Close conversations'), findsNothing);
        expect(tester.getCenter(collapse).dy, right.dy);
        expect(
          tester.getRect(list).right - tester.getCenter(collapse).dx,
          inset,
        );
        expect(
          tester.getRect(find.text('Apollo')).right,
          lessThanOrEqualTo(tester.getRect(collapse).left),
        );
        final openLeft = tester.getRect(pane).left;
        expect(openLeft, greaterThan(tester.getRect(list).right));
        await tester.tap(collapse);
        await tester.pump();
        await tester.pump(halfTransition);
        expect(tester.getRect(pane).left, inExclusiveRange(0, openLeft));
        expectCentred();
        await tester.pumpAndSettle();
        expect(list, findsNothing);
        expect(tester.getCenter(menu), Offset(inset, right.dy));
        expectCentred();
        await tap(tester, menu);
        expect(tester.getRect(pane).left, openLeft);
        expect(collapse, findsOneWidget);
        expect(menu, findsNothing);
        expectCentred();

        tester.view.physicalSize = const Size(800, 680);
        await tester.pumpAndSettle();
        expect(collapse, findsOneWidget);
        tester.view.physicalSize = const Size(799, 680);
        await tester.pumpAndSettle();
        expect(list, findsNothing);
        await tap(tester, menu);
        expect(collapse, findsNothing);
        await tap(tester, find.byTooltip('Close conversations'));
        expect(list, findsNothing);
      },
      variant: desktop,
    );

    testWidgets(
      'should slide in a narrow desktop overlay with its own close button',
      (tester) async {
        await launch(tester, const Size(420, 600));
        await tester.enterText(input, 'Keep this draft');
        final menu = find.byTooltip('Expand sidebar');
        final pointer = tester.getCenter(menu);
        await tester.tap(menu);
        await tester.pump();
        await tester.pump(halfTransition);
        expect(tester.getRect(list).left, lessThan(0));
        await tester.pumpAndSettle();
        expect(menu.hitTestable(), findsNothing);
        expect(tester.getRect(list).contains(pointer), isTrue);
        final close = find.descendant(
          of: list,
          matching: find.byIcon(Icons.close_rounded),
        );
        expect(tester.getCenter(close).dy, pointer.dy);
        await tap(tester, close);
        expect(list, findsNothing);
        expect(tester.getCenter(menu.hitTestable()), pointer);
        expect(find.text('Keep this draft'), findsOneWidget);
      },
      variant: desktop,
    );

    testWidgets('should switch header controls when folding a draft', (
      tester,
    ) async {
      seedThreads();
      await launch(tester, const Size(390, 844));
      await tap(tester, find.text('Dinner plans'));
      await tester.enterText(input, 'Table for four');
      await tap(tester, find.byTooltip('Conversations'));
      expect(tester.getRect(list), const Rect.fromLTWH(0, 0, 390, 844));
      expect(input, findsNothing);
      tester.view.physicalSize = const Size(890, 626);
      await tester.pumpAndSettle();
      final collapse = find.descendant(
        of: list,
        matching: find.byTooltip('Collapse sidebar'),
      );
      final menu = find.byTooltip('Expand sidebar');
      expect(menu, findsNothing);
      expect(find.byTooltip('Close conversations'), findsNothing);
      expect(
        tester.getCenter(collapse).dy,
        tester.getCenter(find.byTooltip('New conversation')).dy,
      );
      expect(find.text('Table for four'), findsOneWidget);
      await tap(tester, collapse);
      expect(list, findsNothing);
      expect(tester.getCenter(menu).dx, lessThan(50));
      await tap(tester, menu);
      expect(collapse, findsOneWidget);
      expect(menu, findsNothing);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(list, findsNothing);
      expect(find.byTooltip('Conversations'), findsOneWidget);
      expect(find.text('Table for four'), findsOneWidget);
    });

    group('when the sidebar moves beside an open chat', () {
      final reply = find.byType(ApolloMarkdownBody);
      final collapse = find.byTooltip('Collapse sidebar');
      final expand = find.byTooltip('Expand sidebar');

      Future<void> openReplies(
        WidgetTester tester,
        List<String> contents,
      ) async {
        await tester.runAsync(
          () => stack.localStore.recordHistoryBatch([
            for (final (index, content) in contents.indexed)
              IncomingChatMessage(
                conversationId: 'Lease',
                serverMessageId: index + 1,
                role: ChatMessageRole.assistant,
                content: content,
                createdAt: stack.clock.now(),
              ),
          ]),
        );
        seedThreads();
        await launch(tester, const Size(852, 883));
        await tap(tester, find.byKey(const ValueKey('conversation-row-Lease')));
      }

      Future<void> openReply(WidgetTester tester, String content) =>
          openReplies(tester, [content]);

      testWidgets('should wrap messages once at their final width', (
        tester,
      ) async {
        await openReply(tester, 'The landlord has 28 days to reply. ' * 12);
        final besideSidebar = tester.getSize(reply).width;

        await tester.tap(collapse);
        final widths = <double>[];
        for (var frame = 0; frame < 5; frame++) {
          await tester.pump(ChatWorkspace.sidebarDuration ~/ 5);
          widths.add(tester.getSize(reply).width);
        }
        await tester.pumpAndSettle();

        expect(widths.toSet(), {680.0});
        expect(tester.getSize(reply).width, 680);
        expect(besideSidebar, lessThan(680));
      });

      testWidgets('should return to the same layout when reversed midway', (
        tester,
      ) async {
        await openReply(tester, 'The landlord has 28 days to reply. ' * 12);
        await tap(tester, collapse);
        final settled = tester.getRect(reply);

        await tester.tap(expand);
        await tester.pump();
        await tester.pump(halfTransition);
        final opening = tester.getRect(reply);
        await tester.binding.handlePopRoute();
        await tester.pump();
        final reversed = tester.getRect(reply);
        await tester.pumpAndSettle();

        expect(opening.left, greaterThan(settled.left));
        expect(reversed.left, closeTo(opening.left, 0.01));
        expect(tester.getRect(reply), settled);
        expect(list, findsNothing);
      });

      testWidgets('should keep the line being read in a long reply in place', (
        tester,
      ) async {
        await openReply(
          tester,
          [
            for (var clause = 1; clause <= 80; clause++)
              'Clause $clause. ${'The landlord has 28 days to reply. ' * 6}',
          ].join('\n\n'),
        );
        Scrollable.of(tester.element(reply)).position.jumpTo(3000);
        await tester.pumpAndSettle();
        final line = find
            .textContaining(RegExp(r'^Clause \d+\.'), findRichText: true)
            .hitTestable()
            .first;
        final text = tester.widget<RichText>(line).text.toPlainText();
        final clause = find.text(text, findRichText: true);
        final before = tester.getTopLeft(clause).dy;
        expect(before, lessThan(200));

        await tap(tester, collapse);

        expect(tester.getTopLeft(clause).dy, closeTo(before, 40));
      });

      testWidgets('should keep a long reply that has just come into view', (
        tester,
      ) async {
        await openReplies(tester, [
          'Can I sublet? ' * 300,
          'Opening line.\n\n${'The landlord has 28 days to reply. ' * 200}',
        ]);
        final opening = find.text('Opening line.', findRichText: true);
        final position = Scrollable.of(tester.element(reply.first)).position;
        final bottom = tester.getRect(find.byType(ChatComposer)).top;
        position.jumpTo(
          position.pixels + bottom - 60 - tester.getTopLeft(opening).dy,
        );
        await tester.pumpAndSettle();
        final before = tester.getTopLeft(opening).dy;
        expect(before, closeTo(bottom - 60, 1));

        await tap(tester, collapse);

        expect(tester.getTopLeft(opening).dy, closeTo(before, 1));
      });

      testWidgets('should not scroll past the newest line', (tester) async {
        await openReply(tester, 'The landlord has 28 days to reply. ' * 200);
        final position = Scrollable.of(tester.element(reply)).position
          ..jumpTo(40);
        await tester.pumpAndSettle();

        await tester.tap(collapse);
        await tester.pump();

        expect(position.pixels, greaterThanOrEqualTo(0));
        await tester.pumpAndSettle();
      });

      testWidgets('should switch at once with reduced motion', (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await openReply(tester, 'The landlord has 28 days to reply. ' * 12);

        await tester.tap(collapse);
        await tester.pump();
        final switched = tester.getRect(reply);
        await tester.pumpAndSettle();

        expect(switched.width, 680);
        expect(tester.getRect(reply), switched);
      });
    });

    testWidgets('should collapse a reopened wide sidebar on Back', (
      tester,
    ) async {
      await launch(tester, const Size(920, 760));
      await tap(tester, find.byTooltip('Collapse sidebar'));
      await tap(tester, find.byTooltip('Expand sidebar'));
      await back(tester);
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);
      expect(list, findsNothing);
    });

    testWidgets('should pop a card reply to Inbox then the previous chat', (
      tester,
    ) async {
      seedThreads();
      stack.gatewayClient.syncedInbox = [
        InboxCard(
          cardId: 42,
          title: 'Backup check',
          content: 'NAS unreachable',
          createdAt: stack.clock.now(),
          isRead: false,
          conversationId: null,
        ),
      ];
      await launch(tester, const Size(390, 844));
      await tap(tester, find.text('Dinner plans'));
      await tap(tester, find.byTooltip('Conversations'));
      await tap(tester, find.byKey(const ValueKey('inbox-row')));
      await tap(tester, find.byKey(const ValueKey('inbox-open-42')));
      await tester.enterText(input, 'Retry later');
      await tap(tester, find.byTooltip('New conversation'));
      await back(tester);
      expect(find.text('Retry later'), findsOneWidget);
      await tap(tester, find.byTooltip('Send message'));
      await back(tester);
      expect(find.text('Inbox'), findsOneWidget);
      expect(find.text('Continue thread'), findsOneWidget);
      await back(tester);
      expect(find.text('Dinner plans'), findsOneWidget);
      expect(find.text('Retry later'), findsNothing);
    });

    testWidgets(
      'should unwind tablet selections before sliding the menu away',
      (tester) async {
        seedThreads();
        await launch(tester, const Size(720, 900));
        await tester.tap(find.byTooltip('Expand sidebar'));
        await tester.pump();
        await tester.pump(halfTransition);
        expect(tester.getRect(list).left, inExclusiveRange(-288, 0));
        await tester.pumpAndSettle();
        final dinner = find.byKey(const ValueKey('conversation-row-Dinner'));
        await tap(tester, dinner);
        await tester.enterText(input, 'For four');
        await tap(tester, find.byKey(const ValueKey('conversation-row-Lease')));
        await tap(tester, dinner);
        expect(find.text('For four'), findsOneWidget);
        await tap(tester, dinner);
        await back(tester);
        expect(find.text('Lease renewal'), findsNWidgets(2));
        await back(tester);
        expect(find.text('Ask anything'), findsOneWidget);
        expect(list, findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(halfTransition);
        expect(tester.getRect(list).left, inExclusiveRange(-288, 0));
        await tester.pumpAndSettle();
        expect(list, findsNothing);
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
          isFalse,
        );
      },
    );

    testWidgets('should skip deleted threads on Back across a resize', (
      tester,
    ) async {
      seedThreads();
      await launch(tester, const Size(920, 760));
      final dinner = find.byKey(const ValueKey('conversation-row-Dinner'));
      await tap(tester, dinner);
      await tap(tester, find.byKey(const ValueKey('conversation-row-Lease')));
      await tester.longPress(dinner);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Delete'));
      await tap(tester, find.text('Delete').last);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.text('Lease renewal'), findsOneWidget);
      await back(tester);
      expect(find.text('Ask anything'), findsOneWidget);
      expect(find.text('Dinner plans'), findsNothing);
    });

    testWidgets(
      'should keep a draft through sidebar and split-screen changes',
      (tester) async {
        await launch(tester, const Size(599, 680));
        await tester.enterText(input, 'Dinner · 東京');
        expect(find.byTooltip('Conversations'), findsOneWidget);
        tester.view.physicalSize = const Size(600, 680);
        await tester.pumpAndSettle();
        expect(list, findsNothing);
        await tester.tap(find.byTooltip('Expand sidebar'));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(list).right,
          lessThan(tester.getRect(input).left),
        );
        await tester.tap(find.byTooltip('Collapse sidebar'));
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(799, 680);
        await tester.pumpAndSettle();
        expect(list, findsNothing);
        tester.view.physicalSize = const Size(800, 680);
        await tester.pumpAndSettle();
        expect(list, findsOneWidget);
        tester.view.physicalSize = const Size(420, 680);
        await tester.pumpAndSettle();
        expect(list, findsNothing);
        expect(find.text('Dinner · 東京'), findsOneWidget);
      },
    );

    testWidgets('should center the chat after collapsing the sidebar', (
      tester,
    ) async {
      await launch(tester, const Size(1366, 768));
      await tester.tap(find.byTooltip('Collapse sidebar'));
      await tester.pumpAndSettle();
      final column = find.byType(ChatComposer);
      expect(tester.getCenter(column).dx, 683);
      expect(tester.getSize(column).width, 720);
    });

    testWidgets(
      'should keep multiline drafts above the keyboard on a short screen',
      (tester) async {
        await launch(tester, const Size(320, 480));
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        await tester.enterText(input, 'one\ntwo\nthree\nfour\nfive\nsix');
        await tester.pumpAndSettle();
        expect(tester.getRect(input).bottom, lessThan(260));
        expect(find.byTooltip('Conversations'), findsOneWidget);
      },
    );

    testWidgets(
      'should replace an open list route and keep chat clear of a hinge',
      (tester) async {
        await launch(tester, const Size(390, 600));
        await tester.tap(find.byTooltip('Conversations'));
        await tester.pumpAndSettle();
        tester.view
          ..physicalSize = const Size(890, 626)
          ..displayFeatures = const [
            ui.DisplayFeature(
              bounds: Rect.fromLTWH(432, 0, 26, 626),
              type: ui.DisplayFeatureType.hinge,
              state: ui.DisplayFeatureState.postureHalfOpened,
            ),
          ];
        await tester.pumpAndSettle();
        expect(tester.getRect(list).right, 432);
        expect(tester.getRect(input).left, greaterThanOrEqualTo(458));
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
          isFalse,
        );

        final collapse = find.byTooltip('Collapse sidebar');
        final menu = find.byTooltip('Expand sidebar');
        expect(tester.getRect(collapse).right, lessThan(432));
        await tap(tester, collapse);
        expect(list, findsNothing);
        expect(tester.getRect(menu).left, greaterThanOrEqualTo(458));
        await tap(tester, menu);
        expect(tester.getRect(list).right, 432);
        expect(menu, findsNothing);
        expect(tester.getRect(collapse).right, lessThan(432));
      },
    );

    testWidgets(
      'should keep the sidebar available when leaving Inbox for a new chat',
      (tester) async {
        await launch(tester, const Size(890, 626));
        await tester.tap(find.byKey(const ValueKey('inbox-row')));
        await settleLiveStreams(tester);
        expect(stack.controller.showingInbox, isTrue);
        expect(list, findsOneWidget);
        await tester.tap(find.byTooltip('New conversation'));
        await settleLiveStreams(tester);
        expect(input, findsOneWidget);
      },
    );

    Future<void> showQuestion(WidgetTester tester) async {
      stack.controller.openConversation('dinner');
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(
        ChatPromptEvent(
          ChatActivePrompt(
            promptId: 'clarify:q1',
            conversationId: 'dinner',
            kind: ChatPromptKind.question,
            timestamp: stack.clock.now(),
            question: ChatQuestionPrompt(question: 'Which time?'),
          ),
          eventId: 'question-1',
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
    }

    testWidgets('should keep questions within the centered chat column', (
      tester,
    ) async {
      await launch(tester, const Size(1440, 800));
      await showQuestion(tester);
      final panel = tester.getRect(find.byKey(const ValueKey('prompt-panel')));
      expect(panel.width, lessThanOrEqualTo(720));
      expect(
        panel.center.dx,
        closeTo((1440 + tester.getRect(list).right) / 2, 1),
      );
    });

    testWidgets('should make room for a question above the cover keyboard', (
      tester,
    ) async {
      await launch(tester, const Size(320, 480));
      await showQuestion(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await settleLiveStreams(tester, settleAnimations: false);
      final compact = tester.getRect(
        find.byKey(const ValueKey('prompt-panel')),
      );
      expect(compact.bottom, lessThanOrEqualTo(220));
      expect(compact.height, greaterThan(140));
      expect(find.byTooltip('New conversation'), findsNothing);
    });
  });
  group('ConversationsScreen', () {
    setUp(usePhoneSize);
    late TestChatStack stack;

    setUp(() async {
      stack = await TestChatStack.open(
        initialTime: DateTime(2026, 12, 10, 19, 26),
      );
    });

    tearDown(() async {
      await stack.dispose();
    });

    testWidgets(
      'should show an unread question in place of a streaming preview',
      (tester) async {
        final now = stack.clock.now();
        stack.gatewayClient.syncedConversations = [
          ChatConversationSummary(
            conversationId: 'dinner',
            title: 'Dinner on Saturday',
            titleSource: ChatConversationTitleSource.user,
            latestMessageId: 1,
            createdAt: now,
            updatedAt: now,
          ),
        ];
        await tester.pumpWidget(_buildShell(stack: stack));
        await settleLiveStreams(tester);
        await tester.tap(find.byTooltip('Conversations'));
        await settleLiveStreams(tester);

        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'dinner',
              status: ChatTurnStatus.started,
              timestamp: now,
            ),
          )
          ..emitEvent(
            ChatDeltaEvent(
              conversationId: 'dinner',
              delta: 'Looking for tables',
              timestamp: now,
            ),
          )
          ..emitEvent(
            ChatPromptEvent(
              ChatActivePrompt(
                promptId: 'clarify:q1',
                conversationId: 'dinner',
                kind: ChatPromptKind.question,
                timestamp: now,
                question: ChatQuestionPrompt(question: 'Which time?'),
              ),
              eventId: 'question-1',
            ),
          );
        await settleLiveStreams(tester);

        final row = find.byKey(
          const ValueKey<String>('conversation-row-dinner'),
        );
        expect(
          find.descendant(
            of: row,
            matching: find.text('Waiting for your answer'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp('Dinner on Saturday.*Unread', dotAll: true),
          ),
          findsOneWidget,
        );
        expect(find.text('Looking for tables'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('Working')), findsNothing);
      },
    );

    testWidgets(
      'should group conversations by Today, Yesterday, and Earlier, show '
      'working state, filter by search, and open a selected thread',
      (tester) async {
        final now = DateTime(2026, 12, 10, 19, 26);
        stack.gatewayClient.syncedConversations = [
          ChatConversationSummary(
            conversationId: 'conv-today',
            title: 'Dinner on Saturday',
            titleSource: ChatConversationTitleSource.llm,
            latestMessageId: 2,
            createdAt: DateTime(2026, 12, 10, 18),
            updatedAt: DateTime(2026, 12, 10, 19, 20),
          ),
          ChatConversationSummary(
            conversationId: 'conv-yesterday',
            title: 'Sprinkler schedule',
            titleSource: ChatConversationTitleSource.llm,
            latestMessageId: 1,
            createdAt: DateTime(2026, 12, 9, 14),
            updatedAt: DateTime(2026, 12, 9, 15),
          ),
          ChatConversationSummary(
            conversationId: 'conv-earlier',
            title: 'Lease renewal questions',
            titleSource: ChatConversationTitleSource.user,
            latestMessageId: 3,
            createdAt: DateTime(2026, 12, 7, 10),
            updatedAt: DateTime(2026, 12, 7, 10),
          ),
        ];

        await tester.pumpWidget(_buildShell(stack: stack));
        await settleLiveStreams(tester);

        stack.gatewayClient
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-yesterday',
                serverMessageId: 1,
                role: ChatMessageRole.assistant,
                content: 'Zone 3 now runs at 6:00 AM.',
                createdAt: DateTime(2026, 12, 9, 15),
              ),
            ),
          )
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-today',
              status: ChatTurnStatus.started,
              timestamp: now,
            ),
          )
          ..emitEvent(
            ChatDeltaEvent(
              conversationId: 'conv-today',
              delta: 'Booking a table at Via Tessa',
              timestamp: now,
            ),
          );
        await settleLiveStreams(tester);

        await tester.tap(find.byTooltip('Conversations'));
        await settleLiveStreams(tester, settleAnimations: false);

        expect(find.byType(ConversationsScreen), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Working')), findsOneWidget);
        expect(find.text('Conversations'), findsOneWidget);
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Yesterday'), findsOneWidget);
        expect(find.text('Earlier'), findsOneWidget);
        expect(find.text('Dinner on Saturday'), findsOneWidget);
        expect(find.text('Booking a table at Via Tessa'), findsOneWidget);
        expect(find.text('Sprinkler schedule'), findsOneWidget);
        expect(find.text('Zone 3 now runs at 6:00 AM.'), findsOneWidget);
        expect(find.text('Lease renewal questions'), findsOneWidget);
        expect(find.text('7:20 PM'), findsOneWidget);

        stack.gatewayClient.emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-today',
            delta: ' for two',
            timestamp: now,
          ),
        );
        await settleLiveStreams(tester, settleAnimations: false);
        expect(
          find.text('Booking a table at Via Tessa for two'),
          findsOneWidget,
        );
        expect(find.text('Wed'), findsOneWidget);
        expect(find.text('Mon'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'zone 3');
        await tester.pump();
        expect(find.text('Sprinkler schedule'), findsOneWidget);
        expect(find.text('Dinner on Saturday'), findsNothing);
        expect(find.text('Lease renewal questions'), findsNothing);

        await tester.enterText(find.byType(TextField), 'does-not-exist');
        await tester.pump(messageSearchDelay);
        await settleLiveStreams(tester, settleAnimations: false);
        expect(find.text('No matching conversations'), findsOneWidget);

        await tester.tap(find.byTooltip('Clear search'));
        await tester.pump();
        expect(find.text('Lease renewal questions'), findsOneWidget);

        await tester.tap(find.text('Sprinkler schedule'));
        await settleLiveStreams(tester);

        expect(find.byType(ConversationsScreen), findsNothing);
        expect(stack.controller.activeConversationId, equals('conv-yesterday'));
        expect(find.text('Sprinkler schedule'), findsOneWidget);
      },
    );

    testWidgets(
      'should rename a conversation via long-press action sheet and show '
      'validation and server conflict errors inline',
      (tester) async {
        stack.gatewayClient.syncedConversations = [
          ChatConversationSummary(
            conversationId: 'conv-1',
            title: 'Lisbon in March',
            titleSource: ChatConversationTitleSource.llm,
            emoji: '🚋',
            latestMessageId: 1,
            createdAt: DateTime(2026, 12, 10, 16),
            updatedAt: DateTime(2026, 12, 10, 16),
          ),
        ];

        await tester.pumpWidget(_buildShell(stack: stack));
        await settleLiveStreams(tester);

        await tester.tap(find.byTooltip('Conversations'));
        await settleLiveStreams(tester);

        expect(find.text('🚋'), findsNothing);
        await tester.longPress(
          find.byKey(const ValueKey<String>('conversation-row-conv-1')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Rename'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);

        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();

        expect(find.text('Rename conversation'), findsOneWidget);
        final dialogField = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );

        await tester.enterText(dialogField, '   ');
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(find.text('Title must not be empty'), findsOneWidget);

        stack.gatewayClient.renameError =
            const ChatConversationConflictException(
              'A conversation with that title already exists',
            );
        await tester.enterText(dialogField, 'Taken title');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(
          find.text('A conversation with that title already exists'),
          findsOneWidget,
        );

        stack.gatewayClient.renameError = null;
        await tester.enterText(dialogField, '  Lisbon   Spring 🇵🇹  ');
        await tester.tap(find.text('Save'));
        await settleLiveStreams(tester);

        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Lisbon Spring 🇵🇹'), findsOneWidget);
        expect(find.text('🚋'), findsNothing);
        expect(
          stack.gatewayClient.renameRequests.last,
          equals(
            const RecordedChatRename(
              conversationId: 'conv-1',
              title: 'Lisbon Spring 🇵🇹',
            ),
          ),
        );
      },
    );

    testWidgets(
      'should delete a conversation after confirmation, surface conflict '
      'errors, and clear active conversation if currently open',
      (tester) async {
        stack.gatewayClient.syncedConversations = [
          ChatConversationSummary(
            conversationId: 'conv-open',
            title: 'Active thread',
            titleSource: ChatConversationTitleSource.user,
            latestMessageId: 1,
            createdAt: DateTime(2026, 12, 10, 16),
            updatedAt: DateTime(2026, 12, 10, 16),
          ),
        ];

        await tester.pumpWidget(_buildShell(stack: stack));
        await settleLiveStreams(tester);

        stack.controller.openConversation('conv-open');
        await settleLiveStreams(tester);
        expect(stack.controller.activeConversationId, equals('conv-open'));

        await tester.tap(find.byTooltip('Conversations'));
        await settleLiveStreams(tester);

        await tester.longPress(
          find.byKey(const ValueKey<String>('conversation-row-conv-open')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(find.text('Delete conversation?'), findsOneWidget);

        stack.gatewayClient.deleteError =
            const ChatConversationConflictException(
              'cannot delete a conversation while Hermes is responding',
            );
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();
        expect(
          find.text('cannot delete a conversation while Hermes is responding'),
          findsOneWidget,
        );

        stack.gatewayClient.deleteError = null;
        await tester.tap(find.text('Delete').last);
        await settleLiveStreams(tester);

        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('No conversations yet'), findsOneWidget);
        expect(stack.controller.activeConversationId, isNull);
        expect(
          stack.gatewayClient.deleteRequests,
          equals(['conv-open', 'conv-open']),
        );
      },
    );

    testWidgets(
      'should render Conversations screen without overflow in light theme '
      'and at 2x text scale with long Unicode titles',
      (tester) async {
        stack.gatewayClient.syncedConversations = [
          ChatConversationSummary(
            conversationId: 'conv-long',
            title: 'A very long conversation title with 日本語 and 🚀✨🎉 ' * 2,
            emoji: '👩🏽‍🚀',
            titleSource: ChatConversationTitleSource.user,
            latestMessageId: 1,
            createdAt: DateTime(2026, 12, 10, 16),
            updatedAt: DateTime(2026, 12, 10, 16),
          ),
        ];

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData.fromView(tester.view)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: _buildShell(stack: stack, theme: ApolloTheme.light()),
          ),
        );
        await settleLiveStreams(tester);

        await tester.tap(find.byTooltip('Conversations'));
        await settleLiveStreams(tester);

        expect(find.text('Conversations'), findsOneWidget);
        expect(find.text('👩🏽‍🚀'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('👩🏽‍🚀')), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp('A very long conversation title')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
