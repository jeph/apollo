import 'dart:convert';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chat_fakes.dart';
import '../../../support/chat_widget_helpers.dart';
import '../../../support/pairing_fakes.dart';

ChatGatewayTarget _buildGatewayTarget() {
  final gateway = buildTestPairedGateway();
  return ChatGatewayTarget(
    relayUri: gateway.relayUri,
    mailboxId: gateway.mailboxId,
    deviceId: gateway.deviceId,
    deviceSecret: gateway.deviceSecret,
    pluginPublicKey: gateway.pluginPublicKey,
  );
}

Widget _wrapTestApp(
  Widget child, {
  Brightness brightness = Brightness.dark,
  bool disableAnimations = true,
  Future<bool> Function(Uri)? launch,
}) {
  final theme = brightness == Brightness.dark
      ? ApolloTheme.dark()
      : ApolloTheme.light();
  final app = MaterialApp(
    theme: theme,
    builder: withDraftScope,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(393, 852),
        disableAnimations: disableAnimations,
      ),
      child: child,
    ),
  );
  return launch == null ? app : ExternalLinks(launch: launch, child: app);
}

List<PersistedMessageEntry> _questions(String chat, DateTime time, int count) =>
    [
      for (var id = 1; id <= count; id++)
        PersistedMessageEntry(
          ChatMessage(
            localId: id,
            conversationId: chat,
            serverMessageId: id,
            role: ChatMessageRole.user,
            content: 'Question $id',
            createdAt: time,
          ),
        ),
    ];

List<ActivityStep> _sampleDinnerSteps() {
  final base = DateTime.utc(2026, 12, 10, 19, 26);
  final searchResultJson = jsonEncode({
    'total': 8,
    'results': [
      {'title': 'Osteria Lume', 'url': 'https://osterialume.example/book'},
      {'title': 'Via Tessa', 'url': 'https://viatessa.example/reserve'},
      {'title': 'Pasta Fiore', 'url': 'https://pastafiore.example'},
    ],
  });
  final extractArgsJson = jsonEncode({
    'urls': [
      'https://viatessa.example',
      'https://osterialume.example',
      'https://pastafiore.example',
    ],
  });
  return [
    ActivityStep(
      stepId: 'thought-1',
      kind: ActivityStepKind.thought,
      status: ActivityStepStatus.completed,
      timestamp: base,
      durationMs: 3000,
      text:
          'They want a table for four this Saturday around 7:30, somewhere '
          'with good pasta that they can walk to from home.\n\n'
          "I'll search for Italian places nearby, open the booking pages, "
          'and check the calendar so nothing clashes on Saturday evening.',
    ),
    ActivityStep(
      stepId: 'tool-1',
      kind: ActivityStepKind.tool,
      status: ActivityStepStatus.completed,
      timestamp: base.add(const Duration(seconds: 3)),
      durationMs: 1800,
      toolName: 'web_search',
      arguments:
          '{"query":"pasta restaurant table for four Saturday 7:30 pm '
          'near home"}',
      result: searchResultJson,
    ),
    ActivityStep(
      stepId: 'tool-2',
      kind: ActivityStepKind.tool,
      status: ActivityStepStatus.completed,
      timestamp: base.add(const Duration(seconds: 5)),
      durationMs: 4100,
      toolName: 'web_extract',
      arguments: extractArgsJson,
      result: '{"pages":3}',
    ),
    ActivityStep(
      stepId: 'tool-3',
      kind: ActivityStepKind.tool,
      status: ActivityStepStatus.completed,
      timestamp: base.add(const Duration(seconds: 9)),
      durationMs: 600,
      toolName: 'calendar_check',
      arguments: '{"date":"Sat 12 Dec"}',
      result: '{"events":[]}',
    ),
    ActivityStep(
      stepId: 'thought-2',
      kind: ActivityStepKind.thought,
      status: ActivityStepStatus.completed,
      timestamp: base.add(const Duration(seconds: 10)),
      durationMs: 2200,
      text: 'All three fit; rank by walk',
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? lastClipboardText;

  setUp(() {
    lastClipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<Object?, Object?>?;
            lastClipboardText = args?['text'] as String?;
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('ConversationScreen activity steps UI', () {
    testWidgets(
      'should show single live activity line, expand mid-turn, and stay '
      'visible above streaming text',
      (tester) async {
        final t0 = DateTime.utc(2026, 12, 10, 19, 26);
        final conversation = Conversation(
          id: 'conv-live',
          title: 'Dinner on Saturday',
          createdAt: t0,
          updatedAt: t0,
        );
        final timeline = _questions('conv-live', t0, 20);

        await tester.pumpWidget(
          _wrapTestApp(
            ConversationScreen(
              conversation: conversation,
              timeline: timeline,
              isWorking: true,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );

        expect(
          find.byKey(const ValueKey<String>('live-activity-line')),
          findsOneWidget,
        );
        expect(find.text('Thinking'), findsOneWidget);

        final reply = ValueNotifier('Three places have a table…');
        addTearDown(reply.dispose);
        final liveSteps = [
          ActivityStep(
            stepId: 'tool-search',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.running,
            timestamp: t0.add(const Duration(seconds: 2)),
            toolName: 'web_search',
            arguments: '{"query":"pasta near home"}',
          ),
        ];

        await tester.pumpWidget(
          _wrapTestApp(
            ConversationScreen(
              conversation: conversation,
              timeline: timeline,
              isWorking: true,
              liveActivitySteps: AlwaysStoppedAnimation(liveSteps),
              streamingText: reply,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.text('Searching the web for pasta near home'),
          findsOneWidget,
        );
        expect(find.text('Three places have a table…'), findsOneWidget);

        final header = find.text('Searching the web for pasta near home');
        final position = tester.getTopLeft(header);
        await tester.tap(header);
        await tester.pump();
        expect(tester.getTopLeft(header), position);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('activity-step-row-tool-search')),
          findsOneWidget,
        );
        expect(find.text('Searched the web'), findsOneWidget);
      },
    );

    testWidgets(
      'should stream thinking into its open detail sheet and follow the '
      'newest text until scrolled up',
      (tester) async {
        final t0 = DateTime.utc(2026, 12, 10, 19, 26);
        final conversation = Conversation(
          id: 'conv-think',
          title: 'Trains',
          createdAt: t0,
          updatedAt: t0,
        );
        ActivityStep thinking(String text, {int? durationMs}) => ActivityStep(
          stepId: 'reasoning-1',
          kind: ActivityStepKind.thought,
          status: durationMs == null
              ? ActivityStepStatus.running
              : ActivityStepStatus.completed,
          timestamp: t0,
          durationMs: durationMs,
          text: text,
        );
        Future<void> show(ActivityStep step) async {
          await tester.pumpWidget(
            _wrapTestApp(
              ConversationScreen(
                conversation: conversation,
                timeline: _questions('conv-think', t0, 1),
                isWorking: true,
                liveActivitySteps: AlwaysStoppedAnimation([step]),
                onOpenMenu: () {},
                onStartNewConversation: () {},
                onSubmitMessage: (_, {required attachments}) async => true,
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        final paragraphs = [
          for (var i = 1; i <= 40; i++) 'Check 🚆 timetable $i.',
        ];
        await show(thinking('Compare both routes.'));
        await tester.tap(find.text('Thinking'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('activity-step-row-reasoning-1')),
        );
        await tester.pumpAndSettle();

        final detailSheet = find.byType(ActivityStepDetailSheet);
        expect(
          find.descendant(of: detailSheet, matching: find.text('Thinking')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: detailSheet, matching: find.text('running')),
          findsOneWidget,
        );

        await show(thinking(paragraphs.join('\n\n')));
        final scroll = tester
            .widget<SingleChildScrollView>(
              find.descendant(
                of: detailSheet,
                matching: find.byType(SingleChildScrollView),
              ),
            )
            .controller!;
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text('Check 🚆 timetable 40.'),
          ),
          findsOneWidget,
        );
        expect(scroll.position.pixels, greaterThan(0));
        expect(scroll.position.extentAfter, 0);

        await tester.drag(
          find.descendant(
            of: detailSheet,
            matching: find.text('Check 🚆 timetable 40.'),
          ),
          const Offset(0, 300),
        );
        await tester.pumpAndSettle();
        final readingAt = scroll.position.pixels;
        await show(
          thinking(
            '${paragraphs.join('\n\n')}\n\nPick the 9:10.',
            durationMs: 4200,
          ),
        );

        expect(scroll.position.pixels, readingAt);
        expect(
          find.descendant(of: detailSheet, matching: find.text('Thought')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: detailSheet, matching: find.text('4.2s')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'should keep an open thinking sheet live once the reply starts streaming',
      (tester) async {
        final t0 = DateTime.utc(2026, 12, 10, 19, 26);
        final conversation = Conversation(
          id: 'conv-think',
          title: 'Trains',
          createdAt: t0,
          updatedAt: t0,
        );
        final reply = ValueNotifier('');
        addTearDown(reply.dispose);
        Future<void> show(
          ActivityStep step, {
          ValueNotifier<String>? streamingText,
        }) async {
          await tester.pumpWidget(
            _wrapTestApp(
              ConversationScreen(
                conversation: conversation,
                timeline: _questions('conv-think', t0, 1),
                isWorking: true,
                streamingText: streamingText,
                liveActivitySteps: AlwaysStoppedAnimation([step]),
                onOpenMenu: () {},
                onStartNewConversation: () {},
                onSubmitMessage: (_, {required attachments}) async => true,
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await show(
          ActivityStep(
            stepId: 'reasoning-1',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.running,
            timestamp: t0,
            text: 'Compare both routes.',
          ),
        );
        await tester.tap(find.text('Thinking'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('activity-step-row-reasoning-1')),
        );
        await tester.pumpAndSettle();

        reply.value = 'Take the Hikari.';
        await show(
          ActivityStep(
            stepId: 'reasoning-1',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.completed,
            timestamp: t0,
            durationMs: 3100,
            text: 'Compare both routes. Hikari is covered by the pass.',
          ),
          streamingText: reply,
        );

        final detailSheet = find.byType(ActivityStepDetailSheet);
        expect(
          find.descendant(of: detailSheet, matching: find.text('Thought')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: detailSheet, matching: find.text('3.1s')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text(
              'Compare both routes. Hikari is covered by the pass.',
            ),
          ),
          findsOneWidget,
        );
      },
    );

    for (final historyLength in [1, 20]) {
      testWidgets(
        'should expand down and collapse in place with $historyLength '
        'earlier messages',
        (tester) async {
          final time = DateTime.utc(2026, 12, 10);
          final steps = [
            for (var i = 0; i < 30; i++)
              ActivityStep(
                stepId: 'thought-$i',
                kind: ActivityStepKind.thought,
                status: ActivityStepStatus.completed,
                timestamp: time,
              ),
          ];
          await tester.pumpWidget(
            _wrapTestApp(
              ConversationScreen(
                conversation: null,
                timeline: [
                  ..._questions('history', time, historyLength),
                  PersistedMessageEntry(
                    ChatMessage(
                      localId: 21,
                      conversationId: 'history',
                      role: ChatMessageRole.assistant,
                      content: 'Here are the results.',
                      createdAt: time,
                      steps: steps,
                    ),
                  ),
                ],
                isWorking: false,
                onOpenMenu: () {},
                onStartNewConversation: () {},
                onSubmitMessage: (_, {required attachments}) async => true,
              ),
            ),
          );
          final header = find.text('Done · 30 steps');
          final position = tester.getTopLeft(header);

          await tester.tap(header);
          await tester.pump();

          expect(tester.getTopLeft(header), position);
          final first = find.byKey(
            const ValueKey('activity-step-row-thought-0'),
          );
          expect(tester.getTopLeft(first).dy, greaterThan(position.dy));
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(header), position);
          await tester.tap(header);
          await tester.pumpAndSettle();
          expect(first, findsNothing);
          expect(tester.getTopLeft(header), position);
          expect(find.byTooltip('Jump to bottom'), findsNothing);
        },
      );
    }

    testWidgets('should restore open and closed activity menus per chat', (
      tester,
    ) async {
      final time = DateTime.utc(2026, 12, 10);
      final calendar = ActivityStep(
        stepId: 'calendar',
        kind: ActivityStepKind.tool,
        status: ActivityStepStatus.completed,
        timestamp: time,
        toolName: 'calendar_check',
      );

      Future<void> openChat(String id, {String liveId = 'search'}) async {
        await tester.pumpWidget(
          _wrapTestApp(
            ConversationScreen(
              key: ValueKey(id),
              conversation: Conversation(
                id: id,
                createdAt: time,
                updatedAt: time,
              ),
              timeline: [
                PersistedMessageEntry(
                  ChatMessage(
                    localId: 1,
                    conversationId: id,
                    role: ChatMessageRole.assistant,
                    content: 'Your calendar is clear.',
                    createdAt: time,
                    steps: [calendar],
                  ),
                ),
              ],
              isWorking: true,
              liveActivitySteps: AlwaysStoppedAnimation([
                ActivityStep(
                  stepId: liveId,
                  kind: ActivityStepKind.tool,
                  status: ActivityStepStatus.running,
                  timestamp: time,
                  toolName: 'web_search',
                ),
              ]),
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await openChat('conv-a');
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();
      await openChat('conv-b');
      expect(find.text('Checked your calendar'), findsNothing);
      await tester.tap(find.text('Searching the web'));
      await tester.pumpAndSettle();

      await openChat('conv-a');
      expect(find.text('Checked your calendar'), findsOneWidget);
      expect(find.text('Searched the web'), findsNothing);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();

      await openChat('conv-b');
      expect(find.text('Searched the web'), findsOneWidget);
      await openChat('conv-a');
      expect(find.text('Done · 1 step'), findsOneWidget);
      expect(find.text('Checked your calendar'), findsNothing);
      await openChat('conv-b', liveId: 'next-search');
      expect(find.text('Searched the web'), findsNothing);
    });

    testWidgets(
      'should collapse persisted steps to Done summary, expand timeline, and '
      'copy formatted tool and thought details',
      (tester) async {
        final t0 = DateTime.utc(2026, 12, 10, 19, 26);
        final opened = <Uri>[];
        final steps = _sampleDinnerSteps();
        final conversation = Conversation(
          id: 'conv-dinner',
          title: 'Dinner on Saturday',
          createdAt: t0,
          updatedAt: t0,
        );
        final timeline = [
          PersistedMessageEntry(
            ChatMessage(
              localId: 1,
              conversationId: 'conv-dinner',
              serverMessageId: 1,
              role: ChatMessageRole.user,
              content: 'Find a table for four on Saturday around 7:30.',
              createdAt: t0,
            ),
          ),
          PersistedMessageEntry(
            ChatMessage(
              localId: 2,
              conversationId: 'conv-dinner',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Three places have a table for four near 7:30.',
              createdAt: t0.add(const Duration(seconds: 12)),
              steps: steps,
            ),
          ),
        ];

        await tester.pumpWidget(
          _wrapTestApp(
            ConversationScreen(
              conversation: conversation,
              timeline: timeline,
              isWorking: false,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
            launch: (uri) async {
              opened.add(uri);
              return true;
            },
          ),
        );

        expect(find.text('Done · 5 steps'), findsOneWidget);
        expect(find.text('Searched the web'), findsNothing);

        await tester.tap(find.text('Done · 5 steps'));
        await tester.pumpAndSettle();

        expect(find.text('Thought'), findsNWidgets(2));
        expect(find.text('Searched the web'), findsOneWidget);
        expect(find.text('Read 3 pages'), findsOneWidget);
        expect(find.text('Checked your calendar'), findsOneWidget);
        expect(find.text('1.8s'), findsOneWidget);
        expect(find.text('4.1s'), findsOneWidget);
        expect(find.text('0.6s'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('activity-step-row-tool-1')),
        );
        await tester.pumpAndSettle();

        final detailSheet = find.byType(ActivityStepDetailSheet);
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text('web_search · 1.8s'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: detailSheet, matching: find.text('Query')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text(
              'pasta restaurant table for four Saturday 7:30 pm near home',
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('Result · 8 found'), findsOneWidget);
        expect(find.text('Osteria Lume'), findsOneWidget);
        expect(find.text('osterialume.example'), findsOneWidget);
        await tester.tap(find.text('Osteria Lume'));
        expect(opened, [Uri.parse('https://osterialume.example/book')]);

        expect(find.text('Raw output'), findsNothing);
        await tester.tap(find.text('Copy'));
        await tester.pump();
        expect(find.text('Copied'), findsOneWidget);
        expect(
          lastClipboardText,
          contains('Osteria Lume (osterialume.example)'),
        );

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('web_search · 1.8s'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('activity-step-row-thought-1')),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: detailSheet, matching: find.text('3.0s')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.textContaining(
              'They want a table for four this Saturday',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Copy'));
        await tester.pump();
        expect(lastClipboardText, contains('They want a table for four'));

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'should render failed tool step and extreme Unicode payloads cleanly '
      'without layout overflow in light theme',
      (tester) async {
        final t0 = DateTime.utc(2026, 12, 10, 19, 26);
        final longToolStep = ActivityStep(
          stepId: 'failed-long',
          kind: ActivityStepKind.tool,
          status: ActivityStepStatus.failed,
          timestamp: t0,
          durationMs: 75000,
          toolName:
              'mcp__super_long_server_name__extremely_verbose_tool_identifier',
          arguments:
              '{"query":"🍣🍜非常长的查询文本_'
              'unbroken_token_abcdefghijklmnopqrstuvwxyz0123456789"}',
          error: 'Timeout after 75s contacting upstream endpoint',
        );
        final timeline = [
          PersistedMessageEntry(
            ChatMessage(
              localId: 1,
              conversationId: 'conv-edge',
              serverMessageId: 1,
              role: ChatMessageRole.assistant,
              content: 'Could not reach the tool.',
              createdAt: t0,
              steps: [longToolStep],
            ),
          ),
        ];

        await tester.pumpWidget(
          _wrapTestApp(
            ConversationScreen(
              conversation: Conversation(
                id: 'conv-edge',
                title: 'Edge case',
                createdAt: t0,
                updatedAt: t0,
              ),
              timeline: timeline,
              isWorking: false,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
            brightness: Brightness.light,
          ),
        );

        final summaryIcon = find.byIcon(Icons.check_circle_outline_rounded);
        expect(tester.widget<Icon>(summaryIcon).color, ApolloColors.latte.ink2);
        await tester.tap(find.text('Done · 1 step'));
        await tester.pumpAndSettle();

        final failedRow = find.byKey(
          const ValueKey<String>('activity-step-row-failed-long'),
        );
        final toolIcon = find.descendant(
          of: failedRow,
          matching: find.byType(Icon),
        );
        expect(tester.widget<Icon>(toolIcon).color, ApolloColors.latte.alert);
        expect(find.text('1m 15s'), findsOneWidget);
        await tester.tap(failedRow);
        await tester.pumpAndSettle();

        final detailSheet = find.byType(ActivityStepDetailSheet);
        expect(
          find.descendant(of: detailSheet, matching: find.text('Error')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text(
              'Timeout after 75s contacting upstream endpoint',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'should show active step label in ConversationsScreen while working',
      (tester) async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final t0 = stack.clock.now();
        await stack.controller.attachGateway(_buildGatewayTarget());
        await stack.service.waitForBackgroundSync();
        await stack.conversations.upsert(
          Conversation(
            id: 'conv-1',
            title: 'Dinner on Saturday',
            latestMessagePreview: 'Find pasta',
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              timestamp: t0,
            ),
          )
          ..emitEvent(
            ChatStepEvent(
              conversationId: 'conv-1',
              step: ActivityStep(
                stepId: 'tool-1',
                kind: ActivityStepKind.tool,
                status: ActivityStepStatus.running,
                timestamp: t0.add(const Duration(seconds: 1)),
                toolName: 'web_search',
                arguments: '{"query":"pasta near home"}',
              ),
            ),
          );
        await tester.pumpWidget(
          _wrapTestApp(
            ConversationsScreen(
              chatController: stack.controller,
              onSelectConversation: (_, {messageId}) {},
              onStartNewConversation: () {},
              onOpenInbox: () {},
              onOpenSettings: () {},
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Searching the web for pasta near home'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Working')), findsOneWidget);
      },
    );
  });

  group('Looks at the screen and phone actions', () {
    final time = DateTime.utc(2026, 12, 22);

    ActivityStep look({
      String? result,
      ActivityStepStatus status = ActivityStepStatus.completed,
    }) => ActivityStep(
      stepId: 'look',
      kind: ActivityStepKind.tool,
      status: status,
      timestamp: time,
      toolName: 'look_at_screen',
      arguments: '{}',
      result: result,
    );

    final thought = ActivityStep(
      stepId: 'thought',
      kind: ActivityStepKind.thought,
      status: ActivityStepStatus.completed,
      timestamp: time,
      text: 'I need to see it.',
    );

    Future<void> show(WidgetTester tester, List<ActivityStep> steps) =>
        tester.pumpWidget(
          _wrapTestApp(
            disableAnimations: false,
            ConversationScreen(
              conversation: null,
              timeline: [
                PersistedMessageEntry(
                  ChatMessage(
                    localId: 1,
                    conversationId: 'trip',
                    role: ChatMessageRole.assistant,
                    content: 'Get off at Portas do Sol.',
                    createdAt: time,
                    steps: steps,
                  ),
                ),
              ],
              isWorking: false,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );

    final done = look(
      result:
          '{"app": "Chrome", "size_bytes": 2048, '
          '"attachment_id": "d39bf9ce67dd4a5ca8a35c6ab346ea15"}',
    );

    testWidgets('should be folded with the other steps', (tester) async {
      await show(tester, [thought, done]);
      final summary = find.text('Done · 2 steps');
      expect(find.text('Looked at Chrome'), findsNothing);
      expect(find.text('Thought'), findsNothing);
      final position = tester.getTopLeft(summary);

      await tester.tap(summary);
      await tester.pumpAndSettle();
      expect(find.text('Looked at Chrome'), findsOneWidget);
      expect(find.text('Thought'), findsOneWidget);
      expect(tester.getTopLeft(summary), position);

      await tester.tap(summary);
      await tester.pumpAndSettle();
      expect(find.text('Looked at Chrome'), findsNothing);
      expect(find.text('Thought'), findsNothing);
      expect(tester.getTopLeft(summary), position);
    });

    testWidgets('should show text without its details when the picture cannot '
        'be opened', (tester) async {
      await show(tester, [
        look(
          result:
              '{"app": null, '
              '"attachment_id": "d39bf9ce67dd4a5ca8a35c6ab346ea15"}',
        ),
      ]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Looked at your screen'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityStepDetailSheet), findsOneWidget);
      expect(find.textContaining('attachment_id'), findsNothing);
    });

    testWidgets('should have no picture to open when Hermes took none', (
      tester,
    ) async {
      await show(tester, [look(result: '{"app": "Chrome"}')]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      await tester.tap(find.text('Looked at Chrome'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityStepDetailSheet), findsOneWidget);
    });

    testWidgets('should explain a failed phone action without raw details', (
      tester,
    ) async {
      await show(tester, [
        ActivityStep(
          stepId: 'tap',
          kind: ActivityStepKind.tool,
          status: ActivityStepStatus.completed,
          timestamp: time,
          toolName: 'phone_tap',
          arguments: '{"element": 4711}',
          result: '{"error": "Do not retry.", "reason": "forbidden"}',
        ),
      ]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Couldn’t tap'));
      await tester.pumpAndSettle();
      expect(
        find.text('Apollo never lets Hermes do this, to keep you safe.'),
        findsOneWidget,
      );
      expect(find.textContaining('Do not retry'), findsNothing);
      expect(find.textContaining('4711'), findsNothing);
    });

    testWidgets('should give the reason for a failure in the details', (
      tester,
    ) async {
      const reason = 'This app hides its contents from screenshots.';
      await show(tester, [
        look(result: '{"error": "Tell the user.", "reason": "blocked"}'),
      ]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();
      expect(find.text(reason), findsNothing);
      await tester.tap(find.text('Couldn’t see your screen'));
      await tester.pumpAndSettle();
      expect(find.text(reason), findsOneWidget);
      expect(find.textContaining('Tell the user'), findsNothing);
      expect(find.text('Result'), findsNothing);
    });

    testWidgets('should not move or claim success after a stopped turn', (
      tester,
    ) async {
      await show(tester, [look(status: ActivityStepStatus.running)]);
      await tester.tap(find.text('Done · 1 step'));
      await tester.pumpAndSettle();
      expect(find.text('Looking at your screen'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
