import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_widgets.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chat_fakes.dart';
import '../../../support/chat_widget_helpers.dart';

final _time = DateTime.utc(2026, 12, 10, 19, 26);

ActivityStep _search(String id, {String result = 'Osteria Lume 🍝'}) =>
    ActivityStep(
      stepId: id,
      kind: ActivityStepKind.tool,
      status: ActivityStepStatus.completed,
      toolName: 'web_search',
      arguments: '{"query":"ristorante 東京"}',
      result: result,
    );

ChatMessage _answer(
  int id, {
  int steps = 0,
  int revision = 1,
  List<String> statuses = const [],
}) => ChatMessage(
  localId: id,
  conversationId: 'dinner',
  serverMessageId: id,
  role: ChatMessageRole.assistant,
  content: 'Answer $id',
  createdAt: _time.add(Duration(minutes: id)),
  storedActivity: StoredActivity(
    firstStepId: 'first-of-$id',
    stepCount: steps,
    revision: revision,
    statuses: statuses,
  ),
);

void main() {
  setUp(usePhoneSize);

  group('Activity of a saved answer', () {
    late Map<int, Completer<List<ActivityStep>>> storage;
    late List<int> loads;
    late PageStorageBucket bucket;

    setUp(() {
      bucket = PageStorageBucket();
      storage = {};
      loads = [];
    });

    Future<List<ActivityStep>> load(ChatMessage message) {
      loads.add(message.localId!);
      return (storage[message.localId!] ??= Completer()).future;
    }

    Future<void> show(
      WidgetTester tester,
      List<ChatMessage> messages, {
      Key? key,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.dark(),
        builder: withDraftScope,
        home: PageStorage(
          bucket: bucket,
          child: ConversationScreen(
            key: key,
            conversation: null,
            timeline: [
              for (final message in messages) PersistedMessageEntry(message),
            ],
            isWorking: false,
            now: _time,
            onOpenMenu: () {},
            onStartNewConversation: () {},
            onSubmitMessage: (_, {required attachments}) async => true,
            loadActivitySteps: load,
          ),
        ),
      ),
    );

    double foldHeight(WidgetTester tester) =>
        tester.getSize(find.byType(CompletedActivityFold)).height;

    testWidgets('should load steps only once expanded, without moving the '
        'chat when they arrive', (tester) async {
      await show(tester, [_answer(1), _answer(2, steps: 2)]);
      expect(find.text('Done · 2 steps'), findsOneWidget);
      expect(find.byType(CompletedActivityFold), findsOneWidget);
      expect(loads, isEmpty);

      await tester.tap(find.text('Done · 2 steps'));
      await tester.pump();
      final height = foldHeight(tester);
      expect(find.text('Searched the web'), findsNothing);

      storage[2]!.complete([_search('a'), _search('b')]);
      await tester.pumpAndSettle();
      expect(find.text('Searched the web'), findsNWidgets(2));
      expect(foldHeight(tester), height);

      await tester.tap(find.text('Done · 2 steps'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done · 2 steps'));
      await tester.pump();
      expect(find.text('Searched the web'), findsNWidgets(2));
      expect(loads, [2]);
    });

    testWidgets('should show statuses above the answer without loading '
        'steps', (tester) async {
      await show(tester, [
        _answer(1, statuses: ['💭 Recalled 3 memories']),
        _answer(2, steps: 1, statuses: ['🌐 Network back']),
      ]);

      final tops = [
        for (final text in [
          'Recalled 3 memories',
          'Answer 1',
          'Network back',
          'Done · 1 step',
          'Answer 2',
        ])
          tester.getTopLeft(find.text(text, findRichText: true)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(find.byType(CompletedActivityFold), findsOneWidget);
      expect(loads, isEmpty);
    });

    testWidgets('should start loading when pressed, so that expanding shows '
        'the steps at once', (tester) async {
      await show(tester, [_answer(1, steps: 1)]);
      final press = await tester.startGesture(
        tester.getCenter(find.text('Done · 1 step')),
      );
      storage[1]!.complete([_search('a')]);
      await tester.pump();
      await press.up();
      await tester.pump();

      expect(find.text('Searched the web'), findsOneWidget);
      expect(loads, [1]);
    });

    testWidgets('should keep showing the live steps until the saved ones have '
        'loaded', (tester) async {
      Future<void> showTurn({
        required List<ActivityStep>? live,
        required List<ChatMessage> messages,
      }) => tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          builder: withDraftScope,
          home: ConversationScreen(
            conversation: Conversation(id: 'dinner', updatedAt: _time),
            timeline: [
              for (final message in messages) PersistedMessageEntry(message),
            ],
            isWorking: live != null,
            liveActivitySteps: live == null
                ? null
                : AlwaysStoppedAnimation(live),
            now: _time,
            onOpenMenu: () {},
            onStartNewConversation: () {},
            onSubmitMessage: (_, {required attachments}) async => true,
            loadActivitySteps: load,
          ),
        ),
      );
      final search = _search('first-of-2');
      await showTurn(live: [search], messages: [_answer(1)]);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pump();

      await showTurn(live: null, messages: [_answer(1), _answer(2, steps: 1)]);
      expect(find.text('Done · 1 step'), findsOneWidget);
      expect(find.text('Searched the web'), findsOneWidget);

      storage[2]!.complete([search]);
      await tester.pumpAndSettle();
      expect(find.text('Searched the web'), findsOneWidget);
      expect(loads, [2]);
    });

    testWidgets('should finish loading while new messages arrive', (
      tester,
    ) async {
      await show(tester, [_answer(1, steps: 1)]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pump();

      await show(tester, [_answer(1, steps: 1), _answer(2)]);
      storage[1]!.complete([_search('a')]);
      await tester.pumpAndSettle();
      await show(tester, [_answer(1, steps: 1), _answer(2), _answer(3)]);

      expect(find.text('Searched the web'), findsOneWidget);
      expect(find.text('Answer 3'), findsOneWidget);
      expect(loads, [1]);
    });

    testWidgets('should show replaced steps and ignore the ones they '
        'replaced', (tester) async {
      await show(tester, [_answer(1, steps: 1)]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pump();
      final outdated = storage.remove(1)!;

      await show(tester, [_answer(1, steps: 2, revision: 3)]);
      storage[1]!.complete([_search('b'), _search('c')]);
      await tester.pumpAndSettle();
      outdated.complete([_search('a')]);
      await tester.pumpAndSettle();

      expect(find.text('Done · 2 steps'), findsOneWidget);
      expect(find.text('Searched the web'), findsNWidgets(2));
    });

    testWidgets('should try again on the next press after steps failed to '
        'load', (tester) async {
      await show(tester, [_answer(1, steps: 1)]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pump();
      storage.remove(1)!.completeError(Exception('database is locked'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      storage[1] = Completer()..complete([_search('a')]);

      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();

      expect(find.text('Searched the web'), findsOneWidget);
      expect(loads, [1, 1]);
    });

    testWidgets('should ignore steps that load after the chat was '
        'deleted', (tester) async {
      await show(tester, [_answer(1, steps: 1)]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pump();

      await show(tester, const []);
      storage[1]!.complete([_search('a')]);
      await tester.pumpAndSettle();

      expect(find.byType(CompletedActivityFold), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('should load again when reopening a chat left '
        'expanded', (tester) async {
      storage[1] = Completer()..complete([_search('a')]);
      await show(tester, [
        _answer(1, steps: 1),
      ], key: const ValueKey('first visit'));
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();

      await show(tester, [
        _answer(1, steps: 1),
      ], key: const ValueKey('second visit'));
      await tester.pumpAndSettle();

      expect(find.text('Searched the web'), findsOneWidget);
    });
  });

  testWidgets('should expand saved activity and open a step while '
      'offline', (tester) async {
    final stack = (await tester.runAsync(
      () => TestChatStack.open(
        connectError: const ChatGatewayUnavailableException('offline'),
      ),
    ))!;
    await tester.runAsync(
      () => stack.messages.upsert(
        IncomingChatMessage(
          conversationId: 'dinner',
          serverMessageId: 1,
          role: ChatMessageRole.assistant,
          content: 'Booked',
          createdAt: _time,
          steps: [_search('a', result: 'Osteria Lume 🍝 東京')],
        ),
      ),
    );
    await tester.pumpWidget(buildChatShell(stack));
    await settleLiveStreams(tester);
    stack.controller.openConversation('dinner');
    await settleLiveStreams(tester, settleAnimations: false);

    await tester.tap(find.text('Done · 1 step'));
    await settleLiveStreams(tester, settleAnimations: false);
    await tester.tap(find.text('Searched the web'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('Osteria Lume 🍝 東京'), findsOneWidget);
    expect(stack.gatewayClient.historyRequests, isEmpty);
  });
}
