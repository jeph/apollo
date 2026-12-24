import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

const _phone = Size(390, 844);
const _wide = Size(1200, 800);

void main() {
  group('Live activity', () {
    late TestChatStack stack;

    setUp(() async => stack = await TestChatStack.open());
    tearDown(() => stack.dispose());

    Future<void> launch(WidgetTester tester, Size size) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        for (final (index, (id, title)) in const [
          ('trip', 'Trip to Kyoto'),
          ('dinner', 'Dinner plans'),
        ].indexed)
          ChatConversationSummary(
            conversationId: id,
            title: title,
            latestMessageId: 1,
            lastReadMessageId: 1,
            latestMessagePreview: 'All set for $id',
            createdAt: now,
            updatedAt: now.subtract(Duration(minutes: index)),
          ),
      ];
      stack.gatewayClient.onFetchHistory ??= (request) async => ChatHistoryPage(
        conversationId: request.conversationId,
        unchanged: false,
        messages: [
          IncomingChatMessage(
            conversationId: request.conversationId,
            serverMessageId: 1,
            role: ChatMessageRole.assistant,
            content: 'All set for ${request.conversationId}',
            createdAt: now,
          ),
        ],
        hasMore: false,
        fingerprint: 'v2:1',
      );
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: ChatShell(
            appearanceController: appearance,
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

    Future<void> openChat(WidgetTester tester, String chat) async {
      stack.controller.openConversation(chat);
      await settleLiveStreams(tester);
    }

    Future<void> hermes(WidgetTester tester, ChatGatewayEvent event) async {
      stack.gatewayClient.emitEvent(event);
      await settleLiveStreams(tester);
    }

    Future<void> turn(
      WidgetTester tester,
      String chat,
      ChatTurnStatus status, {
      String? error,
    }) => hermes(
      tester,
      ChatTurnEvent(
        conversationId: chat,
        status: status,
        error: error,
        timestamp: stack.clock.now(),
      ),
    );

    Future<void> thought(
      WidgetTester tester,
      String chat,
      String id,
      String text, {
      ActivityStepStatus status = ActivityStepStatus.running,
    }) => hermes(
      tester,
      ChatStepEvent(
        conversationId: chat,
        step: ActivityStep(
          stepId: id,
          kind: ActivityStepKind.thought,
          status: status,
          timestamp: stack.clock.now(),
          text: text,
        ),
      ),
    );

    Future<void> search(
      WidgetTester tester,
      String chat,
      String id,
      String query, {
      ActivityStepStatus status = ActivityStepStatus.running,
    }) => hermes(
      tester,
      ChatStepEvent(
        conversationId: chat,
        step: ActivityStep(
          stepId: id,
          kind: ActivityStepKind.tool,
          status: status,
          timestamp: stack.clock.now(),
          toolName: 'web_search',
          arguments: '{"query":"$query"}',
        ),
      ),
    );

    Future<void> think(WidgetTester tester, String chat, String delta) async {
      stack.gatewayClient.emitEvent(
        ChatStepDeltaEvent(
          conversationId: chat,
          stepId: '$chat-thought',
          delta: delta,
        ),
      );
      await tester.idle();
    }

    Future<void> startThinking(WidgetTester tester, String chat) async {
      await turn(tester, chat, ChatTurnStatus.started);
      await thought(tester, chat, '$chat-thought', 'Compare the routes.');
    }

    /// Types that rebuild during [action], which draws every frame it needs.
    Future<List<Type>> rebuildsDuring(Future<void> Function() action) async {
      final rebuilt = <Type>[];
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add(element.widget.runtimeType);
      try {
        await action();
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
      return rebuilt;
    }

    Finder inList(String text) => find.descendant(
      of: find.byType(ConversationsScreen).hitTestable(),
      matching: find.text(text, findRichText: true),
    );
    Finder inChat(String text) => find.descendant(
      of: find.byType(ConversationScreen).hitTestable(),
      matching: find.text(text),
    );
    Finder inDetail(String text) => find.descendant(
      of: find.byType(ActivityStepDetailSheet),
      matching: find.text(text),
    );
    Finder stepRow(String id) =>
        find.byKey(ValueKey<String>('activity-step-row-$id'));

    for (final (layout, size, platform) in const [
      ('on a phone', _phone, TargetPlatform.android),
      ('beside the list on a tablet', _wide, TargetPlatform.iOS),
      ('beside the list on a desktop', _wide, TargetPlatform.macOS),
    ]) {
      testWidgets('should draw nothing for a long thought $layout', (
        tester,
      ) async {
        await launch(tester, size);
        await openChat(tester, 'trip');
        await startThinking(tester, 'trip');
        if (size == _wide) expect(inList('Thinking'), findsOneWidget);

        var frames = 0;
        final rebuilt = await rebuildsDuring(() async {
          for (var i = 0; i < 100; i++) {
            await think(tester, 'trip', ' Check 🚆 $i.');
            if (!tester.binding.hasScheduledFrame) continue;
            frames++;
            await tester.pump();
          }
        });

        expect(rebuilt, isEmpty);
        expect(frames, 0);
        expect(inChat('Thinking'), findsOneWidget);
        final steps = stack.controller.activeLiveActivitySteps!.value;
        expect(steps.single.text, endsWith('Check 🚆 99.'));
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('should leave an open list alone while a chat thinks', (
      tester,
    ) async {
      await launch(tester, _phone);
      await startThinking(tester, 'trip');
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pumpAndSettle();
      expect(inList('Thinking'), findsOneWidget);

      final rebuilt = await rebuildsDuring(() async {
        for (var i = 0; i < 20; i++) {
          await think(tester, 'trip', ' More $i.');
          await tester.pump();
        }
      });

      expect(rebuilt, isEmpty);
    });

    testWidgets('should show every part of a thought in its open detail', (
      tester,
    ) async {
      await launch(tester, _wide);
      await openChat(tester, 'trip');
      await turn(tester, 'trip', ChatTurnStatus.started);
      await search(
        tester,
        'trip',
        'tool',
        'kyoto trains',
        status: ActivityStepStatus.completed,
      );
      await thought(tester, 'trip', 'trip-thought', 'Compare the routes.');
      await tester.tap(inChat('Thinking'));
      await tester.pumpAndSettle();
      await tester.tap(stepRow('trip-thought'));
      await tester.pumpAndSettle();

      final text = StringBuffer('Compare the routes.');
      final rebuilt = await rebuildsDuring(() async {
        for (var i = 0; i < 20; i++) {
          await think(tester, 'trip', ' Part $i.');
          await tester.pump();
          text.write(' Part $i.');
          expect(inDetail('$text'), findsOneWidget);
          expect(
            find.descendant(
              of: stepRow('trip-thought'),
              matching: find.text('$text'),
            ),
            findsOneWidget,
          );
        }
      });

      expect(rebuilt.where((type) => type == ConversationScreen), isEmpty);
      expect(rebuilt.where((type) => type == ConversationsScreen), isEmpty);
      final rowType = tester.widget(stepRow('tool')).runtimeType;
      expect(rebuilt.where((type) => type == rowType), hasLength(20));
    });

    testWidgets('should follow a thought, a tool and the next thought in the '
        'chat and in the list', (tester) async {
      await launch(tester, _wide);
      await openChat(tester, 'trip');
      await turn(tester, 'trip', ChatTurnStatus.started);
      expect(inChat('Thinking'), findsOneWidget);
      expect(inList('Hermes is working...'), findsOneWidget);

      await thought(tester, 'trip', 'trip-thought', 'Compare the routes.');
      expect(inList('Thinking'), findsOneWidget);

      await thought(
        tester,
        'trip',
        'trip-thought',
        'Search first.',
        status: ActivityStepStatus.completed,
      );
      expect(inChat('Search first.'), findsOneWidget);
      expect(inList('Search first.'), findsOneWidget);

      await search(tester, 'trip', 'tool', 'kyoto');
      await search(tester, 'trip', 'tool', 'kyoto by train');
      const label = 'Searching the web for kyoto by train';
      expect(inChat(label), findsOneWidget);
      expect(inList(label), findsOneWidget);

      await thought(tester, 'trip', 'next', 'Now compare prices.');
      expect(inChat('Thinking'), findsOneWidget);
      expect(inList('Thinking'), findsOneWidget);
    });

    testWidgets('should keep the reading position when a step joins an open '
        'activity', (tester) async {
      stack.gatewayClient.onFetchHistory = (request) async => ChatHistoryPage(
        conversationId: 'trip',
        unchanged: false,
        messages: [
          for (var id = 1; id <= 30; id++)
            IncomingChatMessage(
              conversationId: 'trip',
              serverMessageId: id,
              role: ChatMessageRole.user,
              content: 'Question $id',
              createdAt: stack.clock.now(),
            ),
        ],
        hasMore: false,
        fingerprint: 'v2:30',
      );
      await launch(tester, _phone);
      await openChat(tester, 'trip');
      await startThinking(tester, 'trip');
      await tester.tap(inChat('Thinking'));
      await tester.pumpAndSettle();
      await tester.drag(find.text('Question 28'), const Offset(0, 60));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.text('Question 28'));

      await search(tester, 'trip', 'tool', 'kyoto');

      expect(stepRow('tool'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Question 28')), before);
    });

    testWidgets('should tell two working chats apart', (tester) async {
      await launch(tester, _wide);
      await openChat(tester, 'trip');
      await startThinking(tester, 'trip');
      await turn(tester, 'dinner', ChatTurnStatus.started);

      final rebuilt = await rebuildsDuring(
        () => search(tester, 'dinner', 'tool', 'pasta nearby'),
      );
      const dinner = 'Searching the web for pasta nearby';
      expect(inList(dinner), findsOneWidget);
      expect(inList('Thinking'), findsOneWidget);
      expect(inChat('Thinking'), findsOneWidget);
      expect(rebuilt, isNot(contains(ConversationScreen)));

      await openChat(tester, 'dinner');
      expect(inChat(dinner), findsOneWidget);
      await thought(
        tester,
        'trip',
        'trip-thought',
        'Take the Hikari.',
        status: ActivityStepStatus.completed,
      );
      expect(inList('Take the Hikari.'), findsOneWidget);
      expect(inChat('Take the Hikari.'), findsNothing);

      await openChat(tester, 'trip');
      expect(inChat('Take the Hikari.'), findsOneWidget);
      expect(inChat(dinner), findsNothing);
    });

    testWidgets('should catch up after a list covered the chat', (
      tester,
    ) async {
      await launch(tester, _phone);
      await openChat(tester, 'trip');
      await startThinking(tester, 'trip');
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pumpAndSettle();

      await search(tester, 'trip', 'tool', 'kyoto');
      const label = 'Searching the web for kyoto';
      expect(inList(label), findsOneWidget);
      await tester.tap(inList('Trip to Kyoto'));
      await tester.pumpAndSettle();

      expect(inChat(label), findsOneWidget);
    });

    testWidgets('should wait for an answer in the middle of a turn', (
      tester,
    ) async {
      await launch(tester, _wide);
      await openChat(tester, 'trip');
      await startThinking(tester, 'trip');
      await hermes(
        tester,
        ChatPromptEvent(
          ChatActivePrompt(
            promptId: 'clarify:1',
            conversationId: 'trip',
            kind: ChatPromptKind.question,
            timestamp: stack.clock.now(),
            question: ChatQuestionPrompt(
              question: 'Which day?',
              choices: const [ChatPromptChoice(label: 'Friday')],
            ),
          ),
        ),
      );
      final waiting = ChatPromptKind.question.waitingLabel;
      expect(inChat(waiting), findsOneWidget);
      expect(inList(waiting), findsOneWidget);

      await think(tester, 'trip', ' Friday or Saturday?');
      await tester.pump();
      expect(inChat(waiting), findsOneWidget);

      await hermes(
        tester,
        ChatPromptClosedEvent(
          conversationId: 'trip',
          promptId: 'clarify:1',
          kind: ChatPromptKind.question,
          reason: ChatPromptCloseReason.answered,
          timestamp: stack.clock.now(),
        ),
      );
      expect(inChat('Thinking'), findsOneWidget);
      expect(inList('Thinking'), findsOneWidget);
    });

    for (final (outcome, status) in const [
      ('finishes', ChatTurnStatus.finished),
      ('fails', ChatTurnStatus.failed),
      ('is stopped', ChatTurnStatus.stopped),
    ]) {
      testWidgets('should end when the turn $outcome', (tester) async {
        await launch(tester, _wide);
        await openChat(tester, 'trip');
        await startThinking(tester, 'trip');
        await tester.tap(inChat('Thinking'));
        await tester.pumpAndSettle();
        await tester.tap(stepRow('trip-thought'));
        await tester.pumpAndSettle();
        await think(tester, 'trip', ' Last words.');

        await turn(
          tester,
          'trip',
          status,
          error: status == ChatTurnStatus.failed ? 'Overloaded' : null,
        );
        expect(inDetail('Compare the routes. Last words.'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        expect(inChat('Thinking'), findsNothing);
        expect(inList('Thinking'), findsNothing);
        expect(inList('All set for trip'), findsOneWidget);

        await turn(tester, 'trip', ChatTurnStatus.started);
        await thought(tester, 'trip', 'second-thought', 'Try again.');
        expect(inChat('Thinking'), findsOneWidget);
        expect(inList('Thinking'), findsOneWidget);
      });
    }
  });
}
