import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/pairing_fakes.dart';

Future<void> _settleLiveStreams(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  await tester.pumpAndSettle();
}

Widget _buildShell({
  required TestChatStack stack,
  ThemeData? theme,
  VoidCallback? onUnpair,
}) {
  final appearanceController = AppearanceController(
    repository: MemoryAppearanceRepository(),
  );
  return MaterialApp(
    theme: theme ?? ApolloTheme.dark(),
    home: ChatShell(
      appearanceController: appearanceController,
      chatController: stack.controller,
      gateway: buildTestPairedGateway(),
      connectionStatus: GatewayConnectionStatus.connected,
      onCheckConnection: () {},
      onPairDifferentGateway: () {},
      onUnpair: onUnpair ?? () {},
    ),
  );
}

void main() {
  group('New Conversation and Conversation screens', () {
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
      'should create conversation from New Conversation, show live Drift '
      'updates, render Markdown replies, and reopen from recent list',
      (tester) async {
        await tester.pumpWidget(_buildShell(stack: stack));
        await _settleLiveStreams(tester);

        expect(find.text('Thursday 10 December'), findsOneWidget);
        expect(find.text('Good evening'), findsOneWidget);
        expect(find.text('Ask Hermes anything'), findsOneWidget);
        expect(find.text('Pick up where you left off'), findsNothing);

        await tester.enterText(
          find.byType(TextField),
          'Find a table for four on Saturday 🍝',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await _settleLiveStreams(tester);

        expect(stack.controller.activeConversationId, equals('conv-1'));
        expect(
          find.text('Find a table for four on Saturday 🍝'),
          findsNWidgets(2),
        );
        expect(find.text('Ask a follow-up'), findsOneWidget);

        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: stack.clock.now(),
            clientMessageId: 'msg-1',
          ),
        );
        await _settleLiveStreams(tester);
        expect(find.text('Hermes is thinking...'), findsOneWidget);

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
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.finished,
              timestamp: stack.clock.now().add(const Duration(seconds: 3)),
              clientMessageId: 'msg-1',
            ),
          );
        await _settleLiveStreams(tester);

        expect(find.text('Hermes is thinking...'), findsNothing);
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
        await _settleLiveStreams(tester);
        expect(find.text('Dinner on Saturday'), findsOneWidget);
        expect(
          find.text('Find a table for four on Saturday 🍝'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('New conversation'));
        await _settleLiveStreams(tester);

        expect(find.text('Pick up where you left off'), findsOneWidget);
        expect(find.text('Dinner on Saturday'), findsOneWidget);

        await tester.tap(find.text('Dinner on Saturday'));
        await _settleLiveStreams(tester);

        expect(stack.controller.activeConversationId, equals('conv-1'));
        expect(find.text('dart'), findsOneWidget);
      },
    );

    testWidgets('should show Queued outbox status when gateway is offline', (
      tester,
    ) async {
      stack.gatewayClient.sendError = const ChatGatewayUnavailableException(
        'offline',
      );

      await tester.pumpWidget(_buildShell(stack: stack));
      await _settleLiveStreams(tester);

      await tester.enterText(find.byType(TextField), 'Queued offline note');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await _settleLiveStreams(tester);

      expect(find.text('Queued offline note'), findsNWidgets(2));
      expect(find.text('Queued'), findsOneWidget);
    });

    testWidgets(
      'should show validation error when outgoing message exceeds UTF-8 limit',
      (tester) async {
        await tester.pumpWidget(_buildShell(stack: stack));
        await _settleLiveStreams(tester);

        final oversized = 'a' * (maxOutgoingMessageTextBytes + 1);
        final accepted = await stack.controller.submitMessage(oversized);
        await _settleLiveStreams(tester);

        expect(accepted, isFalse);
        expect(
          find.textContaining('exceeds $maxOutgoingMessageTextBytes bytes'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'should render streaming Markdown deltas incrementally, reconcile '
      'cleanly on final message, and switch Send to Stop while Hermes works',
      (tester) async {
        await tester.pumpWidget(_buildShell(stack: stack));
        await _settleLiveStreams(tester);

        await tester.enterText(
          find.byType(TextField),
          'Explain streaming in Dart',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await _settleLiveStreams(tester);

        expect(find.byTooltip('Send message'), findsOneWidget);
        expect(find.byTooltip('Stop response'), findsNothing);

        final t0 = stack.clock.now();
        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0,
            clientMessageId: 'msg-1',
          ),
        );
        await _settleLiveStreams(tester);

        expect(find.text('Hermes is thinking...'), findsOneWidget);
        expect(find.byTooltip('Stop response'), findsOneWidget);
        expect(find.byTooltip('Send message'), findsNothing);

        stack.gatewayClient.emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Here is **live** streaming:\n\n```dart\nfinal n = ',
            timestamp: t0.add(const Duration(milliseconds: 80)),
          ),
        );
        await _settleLiveStreams(tester);

        expect(find.text('Hermes is thinking...'), findsNothing);
        expect(find.byKey(const ValueKey<String>('streaming-reply')), findsOne);
        expect(find.text('dart'), findsOneWidget);

        stack.gatewayClient.emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: '42;\n```\n\nDone 🚀',
            timestamp: t0.add(const Duration(milliseconds: 160)),
          ),
        );
        await _settleLiveStreams(tester);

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
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.finished,
              timestamp: t0.add(const Duration(milliseconds: 260)),
              clientMessageId: 'msg-1',
            ),
          );
        await _settleLiveStreams(tester);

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
        expect(find.byTooltip('Send message'), findsOneWidget);
        expect(find.byTooltip('Stop response'), findsNothing);
      },
    );

    testWidgets(
      'should send stop RPC when tapping Stop and restore Send on turn stopped',
      (tester) async {
        await tester.pumpWidget(_buildShell(stack: stack));
        await _settleLiveStreams(tester);

        await tester.enterText(find.byType(TextField), 'Run long task');
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await _settleLiveStreams(tester);

        final t0 = stack.clock.now();
        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              timestamp: t0,
              clientMessageId: 'msg-1',
            ),
          )
          ..emitEvent(
            ChatDeltaEvent(
              conversationId: 'conv-1',
              delta: 'Working on a long answer...',
              timestamp: t0.add(const Duration(milliseconds: 80)),
            ),
          );
        await _settleLiveStreams(tester);

        final stopCompleter = Completer<ChatStopReceipt>();
        stack.gatewayClient.pendingStopCompleter = stopCompleter;

        await tester.tap(find.byTooltip('Stop response'));
        await tester.pump();
        expect(stack.gatewayClient.stopRequests, equals(['conv-1']));
        expect(stack.controller.isActiveConversationStopping, isTrue);

        await tester.tap(find.byTooltip('Stop response'));
        await tester.pump();
        expect(stack.gatewayClient.stopRequests, equals(['conv-1']));

        stopCompleter.complete(
          ChatStopReceipt(conversationId: 'conv-1', stopped: true),
        );
        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.stopped,
            timestamp: t0.add(const Duration(milliseconds: 200)),
            clientMessageId: 'msg-1',
          ),
        );
        await _settleLiveStreams(tester);

        expect(stack.controller.isActiveConversationWorking, isFalse);
        expect(stack.controller.isActiveConversationStopping, isFalse);
        expect(stack.controller.activeStreamingText, isNull);
        expect(find.byTooltip('Send message'), findsOneWidget);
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

      await tester.pumpWidget(_buildShell(stack: stack));
      await _settleLiveStreams(tester);

      final t0 = stack.clock.now();
      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-a',
            status: ChatTurnStatus.started,
            timestamp: t0,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-a',
            delta: 'Streaming inside Thread A',
            timestamp: t0,
          ),
        );
      await _settleLiveStreams(tester);

      stack.controller.openConversation('conv-a');
      await _settleLiveStreams(tester);
      expect(find.textContaining('Streaming inside Thread A'), findsOneWidget);
      expect(find.byTooltip('Stop response'), findsOneWidget);

      stack.controller.openConversation('conv-b');
      await _settleLiveStreams(tester);
      expect(find.textContaining('Streaming inside Thread A'), findsNothing);
      expect(find.byTooltip('Send message'), findsOneWidget);
      expect(find.byTooltip('Stop response'), findsNothing);
    });

    testWidgets(
      'should show inline composer error when stopTurn fails while keeping '
      'Stop button actionable',
      (tester) async {
        await tester.pumpWidget(_buildShell(stack: stack));
        await _settleLiveStreams(tester);

        await tester.enterText(find.byType(TextField), 'Stop error check');
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        await _settleLiveStreams(tester);

        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              timestamp: stack.clock.now(),
            ),
          )
          ..stopError = const ChatGatewayUnavailableException(
            'Hermes is unreachable',
          );
        await _settleLiveStreams(tester);

        await tester.tap(find.byTooltip('Stop response'));
        await _settleLiveStreams(tester);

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

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        for (final theme in [ApolloTheme.dark(), ApolloTheme.light()]) {
          stack.controller.startNewConversation();
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: _buildShell(stack: stack, theme: theme),
            ),
          );
          await _settleLiveStreams(tester);
          expect(tester.takeException(), isNull);

          stack.controller.openConversation('conv-scale');
          await _settleLiveStreams(tester);
          expect(tester.takeException(), isNull);

          stack.gatewayClient
            ..emitEvent(
              ChatTurnEvent(
                conversationId: 'conv-scale',
                status: ChatTurnStatus.started,
                timestamp: stack.clock.now(),
              ),
            )
            ..emitEvent(
              ChatDeltaEvent(
                conversationId: 'conv-scale',
                delta: 'Streaming **large** text 🚀\n\n```dart\nfinal x = 1;\n',
                timestamp: stack.clock.now(),
              ),
            );
          await _settleLiveStreams(tester);
          expect(find.byTooltip('Stop response'), findsOneWidget);
          expect(tester.takeException(), isNull);

          stack.gatewayClient.emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-scale',
              status: ChatTurnStatus.finished,
              timestamp: stack.clock.now(),
            ),
          );
          await _settleLiveStreams(tester);
        }
      },
    );

    testWidgets('should reconcile newest page on open, load older history on '
        'scroll-up, and preserve scroll position on prepend', (tester) async {
      final paginatedStack = await TestChatStack.open(historyPageSize: 8);
      addTearDown(paginatedStack.dispose);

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
          ChatConversationSummary(
            conversationId: 'conv-scroll',
            title: 'Long thread',
            titleSource: ChatConversationTitleSource.derived,
            latestMessageId: 16,
            createdAt: baseTime,
            updatedAt: baseTime.add(const Duration(minutes: 16)),
          ),
        ]
        ..onFetchHistory = (request) async {
          if (request.beforeId == null) {
            return ChatHistoryPage(
              conversationId: 'conv-scroll',
              unchanged: true,
              hasMore: true,
              fingerprint: request.fingerprint ?? 'v1:newest',
              messages: const [],
            );
          }
          if (request.beforeId == 9) {
            return await olderPageGate.future;
          }
          return ChatHistoryPage(
            conversationId: 'conv-scroll',
            unchanged: false,
            hasMore: false,
            fingerprint: 'v1:empty',
            messages: const [],
          );
        };

      await tester.runAsync(() async {
        await paginatedStack.service.connect(
          ChatGatewayTarget(
            relayUri: Uri.parse('wss://relay.example.com'),
            mailboxId: 'mbx-1',
            deviceId: 'dev-1',
            deviceSecret: Uint8List(32),
            pluginPublicKey: Uint8List(32),
          ),
        );
      });

      tester.view.physicalSize = const Size(390, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildShell(stack: paginatedStack));
      await _settleLiveStreams(tester);

      paginatedStack.controller.openConversation('conv-scroll');
      await _settleLiveStreams(tester);

      expect(paginatedStack.gatewayClient.historyRequests, hasLength(1));
      expect(
        paginatedStack.gatewayClient.historyRequests.first.beforeId,
        isNull,
      );
      expect(
        paginatedStack.gatewayClient.historyRequests.first.fingerprint,
        isNotNull,
      );

      final scrollable = tester.widget<ListView>(find.byType(ListView));
      final scrollController = scrollable.controller!;
      expect(
        scrollController.position.pixels,
        closeTo(scrollController.position.maxScrollExtent, 2),
      );

      await tester.drag(find.byType(ListView), const Offset(0, 900));
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, 900));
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

      final maxExtentBeforePrepend = scrollController.position.maxScrollExtent;
      olderPageGate.complete(
        ChatHistoryPage(
          conversationId: 'conv-scroll',
          unchanged: false,
          hasMore: false,
          fingerprint: 'v1:older',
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
      await _settleLiveStreams(tester);

      expect(
        find.byKey(const ValueKey<String>('loading-older-history')),
        findsNothing,
      );
      expect(
        scrollController.position.maxScrollExtent,
        greaterThan(maxExtentBeforePrepend),
      );
      expect(scrollController.position.pixels, greaterThan(100));
      expect(paginatedStack.controller.activeTimeline, hasLength(16));
    });
  });
}
