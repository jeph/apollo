import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chat_fakes.dart';
import '../../../support/chat_widget_helpers.dart';

Widget _wrapScreen(
  Widget child, {
  Size surfaceSize = const Size(393, 852),
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  return MaterialApp(
    theme: ApolloTheme.dark(),
    builder: withDraftScope,
    home: MediaQuery(
      data: MediaQueryData(
        size: surfaceSize,
        padding: padding,
        viewInsets: viewInsets,
        textScaler: textScaler,
      ),
      child: child,
    ),
  );
}

Conversation _conversation({String title = 'Dinner on Saturday'}) {
  return Conversation(
    id: 'conv-1',
    title: title,
    updatedAt: DateTime.utc(2026, 12, 12, 10),
  );
}

ChatActivePrompt _singleSelectPrompt() {
  return ChatActivePrompt(
    promptId: 'clarify:time',
    conversationId: 'conv-1',
    kind: ChatPromptKind.question,
    timestamp: DateTime.utc(2026, 12, 12, 10),
    question: ChatQuestionPrompt(
      question: 'Which time should I book?',
      choices: const [
        ChatPromptChoice(label: '7:30 PM', recommended: true),
        ChatPromptChoice(label: '7:15 PM'),
        ChatPromptChoice(label: '7:45 PM'),
      ],
    ),
  );
}

ChatActivePrompt _multiSelectPrompt() {
  return ChatActivePrompt(
    promptId: 'clarify:digest',
    conversationId: 'conv-1',
    kind: ChatPromptKind.question,
    timestamp: DateTime.utc(2026, 12, 12, 10),
    question: ChatQuestionPrompt(
      question: 'What should the digest include?',
      multiSelect: true,
      choices: const [
        ChatPromptChoice(label: 'Calendar', recommended: true),
        ChatPromptChoice(label: 'Weather'),
        ChatPromptChoice(label: 'Deliveries'),
        ChatPromptChoice(label: 'News headlines'),
      ],
    ),
  );
}

ChatActivePrompt _fourButtonApprovalPrompt() {
  return ChatActivePrompt(
    promptId: 'approval:req-1',
    conversationId: 'conv-1',
    kind: ChatPromptKind.approval,
    timestamp: DateTime.utc(2026, 12, 12, 10),
    approval: ChatApprovalPrompt(
      command: 'rm -rf /volume1/backups/2025-11-*',
      reason: 'recursive delete',
      timeoutSeconds: 300,
      actions: const [
        ChatApprovalAction(
          label: 'Allow Once',
          choice: 'once',
          style: ChatPromptActionStyle.primary,
        ),
        ChatApprovalAction(
          label: 'Allow Session',
          choice: 'session',
          style: ChatPromptActionStyle.secondary,
        ),
        ChatApprovalAction(
          label: 'Always Allow',
          choice: 'always',
          style: ChatPromptActionStyle.secondary,
        ),
        ChatApprovalAction(
          label: 'Deny',
          choice: 'deny',
          style: ChatPromptActionStyle.danger,
        ),
      ],
    ),
  );
}

Future<void> _pumpPromptScreen(
  WidgetTester tester, {
  required ChatActivePrompt prompt,
  ChatConnectionSnapshot connectionSnapshot =
      const ChatConnectionSnapshot.connected(),
  bool isRespondingToPrompt = false,
  String title = 'Dinner on Saturday',
  List<ChatPromptResponse>? submitted,
  Size surfaceSize = const Size(393, 852),
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
  TextScaler textScaler = TextScaler.noScaling,
}) async {
  await tester.pumpWidget(
    _wrapScreen(
      ConversationScreen(
        conversation: _conversation(title: title),
        timeline: const [],
        isWorking: true,
        now: DateTime.utc(2026, 12, 12, 10),
        activePrompt: prompt,
        connectionSnapshot: connectionSnapshot,
        isRespondingToPrompt: isRespondingToPrompt,
        onOpenMenu: () {},
        onStartNewConversation: () {},
        onSubmitMessage: (_, {required attachments}) async => true,
        onRespondToPrompt: (_, response) async {
          submitted?.add(response);
          return true;
        },
      ),
      surfaceSize: surfaceSize,
      padding: padding,
      viewInsets: viewInsets,
      textScaler: textScaler,
    ),
  );
  await tester.pump();
}

void main() {
  group('QuestionPromptPanel in ConversationScreen', () {
    testWidgets(
      'should replace composer and place Recommended label above the choice '
      'row',
      (tester) async {
        await _pumpPromptScreen(tester, prompt: _singleSelectPrompt());

        expect(find.byType(ChatComposer), findsNothing);
        expect(find.text('Waiting for your answer'), findsOneWidget);
        expect(find.text('Hermes asks'), findsOneWidget);
        expect(find.text('Which time should I book?'), findsOneWidget);
        expect(find.text('Recommended'), findsOneWidget);

        final recommendedRect = tester.getRect(find.text('Recommended'));
        final firstChoiceRect = tester.getRect(
          find.byKey(const ValueKey<String>('question-choice-0')),
        );
        expect(recommendedRect.bottom, lessThanOrEqualTo(firstChoiceRect.top));
      },
    );

    testWidgets('should pause prompt answers until the relay reconnects', (
      tester,
    ) async {
      final submitted = <ChatPromptResponse>[];
      final prompt = _singleSelectPrompt();
      final choice = find.byKey(const ValueKey<String>('question-choice-0'));
      await _pumpPromptScreen(
        tester,
        prompt: prompt,
        submitted: submitted,
        connectionSnapshot: ChatConnectionSnapshot(
          state: ChatGatewayConnectionState.connecting,
          unreachableReason: ChatUnreachableReason.relay,
        ),
      );
      expect(find.text('Connecting…'), findsOneWidget);
      expect(find.text("Can't reach the relay"), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(
        tester.getBottomLeft(find.text("Can't reach the relay")).dy,
        lessThan(tester.getTopLeft(find.text('Hermes asks')).dy),
      );
      await tester.tap(choice);
      await tester.pump();
      expect(submitted, isEmpty);
      await _pumpPromptScreen(tester, prompt: prompt, submitted: submitted);
      await tester.tap(choice);
      await tester.pump();
      expect(submitted, [const ChatSingleChoiceResponse('7:30 PM')]);
    });
    testWidgets('should restore a draft answer if the same prompt returns '
        'after relay reconnection', (tester) async {
      final stack = await TestChatStack.open(
        syncedPrompts: [_singleSelectPrompt()],
      );
      addTearDown(stack.dispose);
      await stack.controller.attachGateway(
        ChatGatewayTarget(
          relayUri: Uri.parse('wss://relay.example.test'),
          mailboxId: 'mailbox-1',
          deviceId: 'device-1',
          deviceSecret: Uint8List(32),
          pluginPublicKey: Uint8List(32),
        ),
      );
      stack.controller.openConversation('conv-1');
      await tester.pumpWidget(
        _wrapScreen(
          ListenableBuilder(
            listenable: stack.controller,
            builder: (context, _) => ConversationScreen.fromController(
              controller: stack.controller,
              onOpenMenu: () {},
            ),
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      final input = find.byKey(
        const ValueKey<String>('question-free-text-input'),
      );
      await tester.enterText(input, '8:00 PM on the patio');
      await tester.pump();
      stack.gatewayClient
        ..connectError = const ChatGatewayUnavailableException(
          'relay offline',
          reason: ChatUnreachableReason.relay,
        )
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await settleLiveStreams(tester);
      expect(stack.delayScheduler.fireNext(), isTrue);
      await settleLiveStreams(tester);
      expect(find.text("Can't reach the relay"), findsOneWidget);
      expect(input, findsNothing);
      stack.gatewayClient.connectError = null;
      expect(stack.delayScheduler.fireNext(), isTrue);
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('8:00 PM on the patio'), findsOneWidget);
      expect(stack.gatewayClient.promptResponses, isEmpty);
      await tester.tap(
        find.byKey(const ValueKey<String>('question-free-text-send')),
      );
      await tester.pump();
      expect(
        stack.gatewayClient.promptResponses.single.text,
        '8:00 PM on the patio',
      );
    });
    testWidgets('should submit tapped single choice immediately', (
      tester,
    ) async {
      final submitted = <ChatPromptResponse>[];
      await _pumpPromptScreen(
        tester,
        prompt: _singleSelectPrompt(),
        submitted: submitted,
      );

      await tester.tap(find.byKey(const ValueKey<String>('question-choice-0')));
      await tester.pump();

      expect(submitted, equals([const ChatSingleChoiceResponse('7:30 PM')]));
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('should center a short answer at ${scale}x text size', (
        tester,
      ) async {
        const size = Size(320, 568);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await _pumpPromptScreen(
          tester,
          prompt: _singleSelectPrompt(),
          surfaceSize: size,
          textScaler: TextScaler.linear(scale),
        );
        final field = find.byKey(const ValueKey('question-free-text-input'));
        final send = find.byKey(const ValueKey('question-free-text-send'));
        await tester.ensureVisible(field);
        await tester.enterText(field, 'Y');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final text = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        expect(
          tester.getCenter(text).dy,
          closeTo(tester.getCenter(send).dy, 0.5),
        );
      });
    }

    testWidgets('should keep the question and answer above a phone keyboard', (
      tester,
    ) async {
      const size = Size(375, 667);
      const keyboardHeight = 260.0;
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpPromptScreen(
        tester,
        prompt: _singleSelectPrompt(),
        surfaceSize: size,
        padding: const EdgeInsets.only(top: 20),
        viewInsets: const EdgeInsets.only(bottom: keyboardHeight),
      );
      final field = find.byKey(const ValueKey('question-free-text-input'));
      await tester.enterText(field, '8:15');
      await tester.pumpAndSettle();

      final panel = tester.getRect(find.byKey(const ValueKey('prompt-panel')));
      expect(
        tester.getRect(find.text('Which time should I book?')).top,
        greaterThanOrEqualTo(panel.top),
      );
      expect(tester.getRect(field).bottom, lessThanOrEqualTo(panel.bottom));
      expect(panel.bottom, lessThanOrEqualTo(size.height - keyboardHeight));
    });

    testWidgets('should send the full pasted answer above the keyboard', (
      tester,
    ) async {
      const size = Size(360, 640);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final submitted = <ChatPromptResponse>[];
      await _pumpPromptScreen(
        tester,
        prompt: _singleSelectPrompt(),
        surfaceSize: size,
        viewInsets: const EdgeInsets.only(bottom: 280),
        submitted: submitted,
      );
      final field = find.byKey(const ValueKey('question-free-text-input'));
      final answer = 'Tomorrow at 10:00 in São Paulo.\n' * 100;
      await tester.ensureVisible(field);
      await tester.enterText(field, answer);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('question-free-text-send')));
      await tester.pump();

      expect(submitted, [ChatFreeTextResponse(answer.trim())]);
    });

    testWidgets('should ignore blank free-text and submit non-empty text', (
      tester,
    ) async {
      final submitted = <ChatPromptResponse>[];
      await _pumpPromptScreen(
        tester,
        prompt: _singleSelectPrompt(),
        submitted: submitted,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('question-free-text-input')),
        '   ',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('question-free-text-send')),
      );
      await tester.pump();
      expect(submitted, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('question-free-text-input')),
        '8:00 PM on the patio 🍝',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('question-free-text-send')),
      );
      await tester.pump();

      expect(
        submitted,
        equals([const ChatFreeTextResponse('8:00 PM on the patio 🍝')]),
      );
    });

    testWidgets('should ignore taps while an answer is being sent', (
      tester,
    ) async {
      final submitted = <ChatPromptResponse>[];
      final prompt = _singleSelectPrompt();
      await _pumpPromptScreen(tester, prompt: prompt, submitted: submitted);
      await tester.enterText(
        find.byKey(const ValueKey<String>('question-free-text-input')),
        '8:00 PM',
      );
      await _pumpPromptScreen(
        tester,
        prompt: prompt,
        submitted: submitted,
        isRespondingToPrompt: true,
      );

      await tester.tap(find.byKey(const ValueKey<String>('question-choice-0')));
      await tester.tap(
        find.byKey(const ValueKey<String>('question-free-text-send')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('question-skip-button')),
      );
      await tester.pump();

      expect(submitted, isEmpty);
    });

    testWidgets('should keep selected choices while they are being sent', (
      tester,
    ) async {
      final submitted = <ChatPromptResponse>[];
      final prompt = _multiSelectPrompt();
      await _pumpPromptScreen(tester, prompt: prompt, submitted: submitted);
      await tester.tap(find.byKey(const ValueKey<String>('question-choice-2')));
      await _pumpPromptScreen(
        tester,
        prompt: prompt,
        submitted: submitted,
        isRespondingToPrompt: true,
      );

      await tester.tap(find.byKey(const ValueKey<String>('question-choice-0')));
      await tester.tap(
        find.byKey(const ValueKey<String>('question-multi-submit')),
      );
      await tester.pump();

      expect(find.text('Send 1 choice'), findsOneWidget);
      expect(submitted, isEmpty);
    });

    testWidgets('should submit skip response when Skip is tapped', (
      tester,
    ) async {
      final submitted = <ChatPromptResponse>[];
      await _pumpPromptScreen(
        tester,
        prompt: _singleSelectPrompt(),
        submitted: submitted,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('question-skip-button')),
      );
      await tester.pump();

      expect(submitted, equals([const ChatSkipQuestionResponse()]));
    });

    testWidgets(
      'should wrap long choices cleanly and scroll tall panels without '
      'overflow',
      (tester) async {
        final prompt = ChatActivePrompt(
          promptId: 'clarify:dentist',
          conversationId: 'conv-1',
          kind: ChatPromptKind.question,
          timestamp: DateTime.utc(2026, 12, 12, 10),
          question: ChatQuestionPrompt(
            question:
                'The clinic has three openings next. '
                'Which one should I ask for?',
            choices: const [
              ChatPromptChoice(
                label:
                    'Friday 12 December at 9:15 AM with Dr. Okafor, '
                    'before your stand-up and sprint planning meeting',
                recommended: true,
              ),
              ChatPromptChoice(
                label:
                    'Monday 15 December at 4:40 PM with Dr. Lindqvist, '
                    'who you have not seen before at the downtown branch',
              ),
              ChatPromptChoice(
                label:
                    'Thursday as planned, but at the Riverside clinic, '
                    '25 minutes further away near the harbour bridge',
              ),
            ],
          ),
        );

        await _pumpPromptScreen(
          tester,
          prompt: prompt,
          title: 'Dentist appointment',
          surfaceSize: const Size(360, 640),
        );

        expect(tester.takeException(), isNull);
        final firstChoiceRect = tester.getRect(
          find.byKey(const ValueKey<String>('question-choice-0')),
        );
        expect(firstChoiceRect.height, greaterThan(60));
      },
    );

    testWidgets(
      'should fit tall multi-line question panel without overflow when '
      'software keyboard reduces viewport height',
      (tester) async {
        final prompt = ChatActivePrompt(
          promptId: 'clarify:clinic',
          conversationId: 'conv-1',
          kind: ChatPromptKind.question,
          timestamp: DateTime.utc(2026, 12, 12, 10),
          question: ChatQuestionPrompt(
            question:
                'The clinic has three openings next. Which one should I ask '
                'for?',
            choices: const [
              ChatPromptChoice(
                label:
                    'Friday 12 December at 9:15 AM with Dr. Okafor, before '
                    'your stand-up',
                recommended: true,
              ),
              ChatPromptChoice(
                label:
                    'Monday 15 December at 4:40 PM with Dr. Lindqvist, who you '
                    "haven't seen before",
              ),
              ChatPromptChoice(
                label:
                    'Thursday as planned, but at the Riverside clinic, 25 '
                    'minutes further away',
              ),
            ],
          ),
        );

        await _pumpPromptScreen(
          tester,
          prompt: prompt,
          title: 'Clinic appointment',
          surfaceSize: const Size(402, 874),
          padding: const EdgeInsets.only(top: 62, bottom: 34),
          viewInsets: const EdgeInsets.only(bottom: 328),
        );

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey<String>('prompt-panel')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'should keep multi-select submit disabled until at least one choice is '
      'selected',
      (tester) async {
        final submitted = <ChatPromptResponse>[];
        await _pumpPromptScreen(
          tester,
          prompt: _multiSelectPrompt(),
          title: 'Morning digest',
          submitted: submitted,
        );

        expect(find.text('Send choices'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('question-multi-submit')),
        );
        await tester.pump();

        expect(submitted, isEmpty);
      },
    );

    testWidgets(
      'should update multi-select count label and submit selected choices in '
      'display order',
      (tester) async {
        final submitted = <ChatPromptResponse>[];
        await _pumpPromptScreen(
          tester,
          prompt: _multiSelectPrompt(),
          title: 'Morning digest',
          submitted: submitted,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('question-choice-2')),
        );
        await tester.pump();
        expect(find.text('Send 1 choice'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('question-choice-0')),
        );
        await tester.pump();
        expect(find.text('Send 2 choices'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('question-multi-submit')),
        );
        await tester.pump();

        expect(
          submitted,
          equals([
            ChatMultiChoiceResponse(const ['Calendar', 'Deliveries']),
          ]),
        );
      },
    );
  });

  group('ApprovalPromptPanel in ConversationScreen', () {
    testWidgets(
      "should display command, reason, timeout, and Hermes's four approval "
      'buttons in layout order',
      (tester) async {
        await _pumpPromptScreen(
          tester,
          prompt: _fourButtonApprovalPrompt(),
          title: 'Space on the NAS',
        );

        expect(find.text('Waiting for your OK'), findsOneWidget);
        expect(find.text('Run this command?'), findsOneWidget);
        expect(find.text('terminal'), findsOneWidget);
        expect(find.text('rm -rf /volume1/backups/2025-11-*'), findsOneWidget);
        expect(
          find.textContaining('Why it was flagged: recursive delete'),
          findsOneWidget,
        );
        expect(
          find.text("It won't run unless you answer within 5 minutes."),
          findsOneWidget,
        );

        final onceRect = tester.getRect(
          find.byKey(const ValueKey<String>('approval-action-once')),
        );
        final sessionRect = tester.getRect(
          find.byKey(const ValueKey<String>('approval-action-session')),
        );
        final alwaysRect = tester.getRect(
          find.byKey(const ValueKey<String>('approval-action-always')),
        );
        final denyRect = tester.getRect(
          find.byKey(const ValueKey<String>('approval-action-deny')),
        );
        expect(sessionRect.top, closeTo(alwaysRect.top, 2));
        expect(onceRect.bottom, lessThan(sessionRect.top));
        expect(sessionRect.bottom, lessThan(denyRect.top));
      },
    );

    testWidgets('should stack secondary actions when large text needs room', (
      tester,
    ) async {
      const size = Size(320, 568);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpPromptScreen(
        tester,
        prompt: _fourButtonApprovalPrompt(),
        surfaceSize: size,
        textScaler: const TextScaler.linear(2),
      );

      final session = tester.getRect(find.text('Allow Session'));
      final always = tester.getRect(find.text('Always Allow'));
      expect(session.bottom, lessThan(always.top));
    });

    testWidgets('should ignore taps while a decision is being sent', (
      tester,
    ) async {
      final submitted = <ChatPromptResponse>[];
      await _pumpPromptScreen(
        tester,
        prompt: _fourButtonApprovalPrompt(),
        submitted: submitted,
        isRespondingToPrompt: true,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('approval-action-once')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('approval-action-deny')),
      );
      await tester.pump();

      expect(submitted, isEmpty);
    });

    testWidgets('should submit tapped approval decision', (tester) async {
      final submitted = <ChatPromptResponse>[];
      await _pumpPromptScreen(
        tester,
        prompt: _fourButtonApprovalPrompt(),
        title: 'Space on the NAS',
        submitted: submitted,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('approval-action-session')),
      );
      await tester.pump();

      expect(
        submitted,
        equals([
          const ChatApprovalDecisionResponse(
            choice: 'session',
            label: 'Allow Session',
          ),
        ]),
      );
    });

    testWidgets(
      'should omit Why it was flagged when reason is absent and render fewer '
      'buttons cleanly',
      (tester) async {
        final submitted = <ChatPromptResponse>[];
        final prompt = ChatActivePrompt(
          promptId: 'approval:req-2',
          conversationId: 'conv-1',
          kind: ChatPromptKind.approval,
          timestamp: DateTime.utc(2026, 12, 12, 10),
          approval: ChatApprovalPrompt(
            command:
                'find /volume1/backups -name "*.tar.zst" -mtime +30 -delete '
                '&& docker system prune --all --volumes --force',
            timeoutSeconds: 300,
            actions: const [
              ChatApprovalAction(
                label: 'Allow Once',
                choice: 'once',
                style: ChatPromptActionStyle.primary,
              ),
              ChatApprovalAction(
                label: 'Deny',
                choice: 'deny',
                style: ChatPromptActionStyle.danger,
              ),
            ],
          ),
        );

        await _pumpPromptScreen(
          tester,
          prompt: prompt,
          title: 'Space on the NAS',
          submitted: submitted,
        );

        expect(find.textContaining('Why it was flagged'), findsNothing);
        expect(find.text('Allow Once'), findsOneWidget);
        expect(find.text('Deny'), findsOneWidget);
        expect(find.text('Allow Session'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('approval-action-deny')),
        );
        await tester.pump();
        expect(
          submitted,
          equals([
            const ChatApprovalDecisionResponse(choice: 'deny', label: 'Deny'),
          ]),
        );
      },
    );
  });

  group('Several approvals in ConversationScreen', () {
    ChatPromptEvent approval(String id, String command) => ChatPromptEvent(
      ChatActivePrompt(
        promptId: id,
        conversationId: 'conv-1',
        kind: ChatPromptKind.approval,
        timestamp: DateTime.utc(2026, 12, 12, 10),
        approval: ChatApprovalPrompt(
          command: command,
          actions: const [
            ChatApprovalAction(
              label: 'Allow Once',
              choice: 'once',
              style: ChatPromptActionStyle.primary,
            ),
          ],
        ),
      ),
    );

    Future<TestChatStack> openChat(WidgetTester tester) async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      await stack.service.connect(
        ChatGatewayTarget(
          relayUri: Uri.parse('wss://relay.example.com'),
          mailboxId: 'mailbox-1',
          deviceId: 'device-1',
          deviceSecret: Uint8List.fromList(List<int>.filled(32, 1)),
          pluginPublicKey: Uint8List.fromList(List<int>.filled(32, 2)),
        ),
      );
      stack.controller.openConversation('conv-1');
      await tester.pumpWidget(
        _wrapScreen(
          ListenableBuilder(
            listenable: stack.controller,
            builder: (context, _) => ConversationScreen.fromController(
              controller: stack.controller,
              onOpenMenu: () {},
            ),
          ),
        ),
      );
      stack.gatewayClient
        ..emitEvent(approval('approval:1', 'rm first'))
        ..emitEvent(approval('approval:2', 'rm second'));
      await tester.pump();
      await tester.pump();
      return stack;
    }

    final allow = find.byKey(const ValueKey<String>('approval-action-once'));
    List<String> answered(TestChatStack stack) => [
      for (final response in stack.gatewayClient.promptResponses)
        response.promptId,
    ];

    testWidgets('should show the oldest, then the next', (tester) async {
      final stack = await openChat(tester);
      expect(find.text('rm first'), findsOneWidget);
      expect(find.text('1 more after this'), findsOneWidget);

      await tester.tap(allow);
      await tester.pump();
      await tester.pump();
      expect(find.text('rm second'), findsOneWidget);
      expect(find.textContaining('more after this'), findsNothing);

      await tester.pump(const Duration(seconds: 1));
      await tester.tap(allow);
      await tester.pump();
      await tester.pump();
      expect(answered(stack), ['approval:1', 'approval:2']);
      expect(find.byType(ChatComposer), findsOneWidget);
    });

    testWidgets('should not take a tap meant for the one before', (
      tester,
    ) async {
      final stack = await openChat(tester);
      await tester.tap(allow);
      await tester.pump();
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(allow);
      await tester.pump(const Duration(milliseconds: 200));

      expect(answered(stack), ['approval:1']);
      expect(find.text('rm second'), findsOneWidget);
    });

    testWidgets('should not take it when the next one opens a moment later', (
      tester,
    ) async {
      final stack = await openChat(tester);
      await tester.tap(allow);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(allow);
      await tester.pump();
      await tester.pump();
      expect(allow, findsNothing);

      stack.gatewayClient.emitEvent(approval('approval:3', 'rm second'));
      await tester.pump();
      await tester.pump();
      await tester.tap(allow);
      await tester.pump();
      expect(answered(stack), ['approval:1', 'approval:2']);

      await tester.pump(const Duration(seconds: 1));
      await tester.tap(allow);
      await tester.pump();
      expect(answered(stack), ['approval:1', 'approval:2', 'approval:3']);
    });

    testWidgets('should take a tap on the first one at once', (tester) async {
      final stack = await openChat(tester);
      await tester.tap(allow);
      await tester.pump();
      expect(answered(stack), ['approval:1']);
    });
  });

  group('Answered prompt activity integration', () {
    testWidgets(
      'should restore composer on answer and show Question and Answer in '
      'completed activity detail sheet',
      (tester) async {
        final stack = await TestChatStack.open(
          initialTime: DateTime.utc(2026, 12, 12, 10),
        );
        addTearDown(stack.dispose);
        await stack.service.connect(
          ChatGatewayTarget(
            relayUri: Uri.parse('wss://relay.example.com'),
            mailboxId: 'mailbox-1',
            deviceId: 'device-1',
            deviceSecret: Uint8List.fromList(List<int>.filled(32, 1)),
            pluginPublicKey: Uint8List.fromList(List<int>.filled(32, 2)),
          ),
        );
        stack.controller.openConversation('conv-1');

        await tester.pumpWidget(
          _wrapScreen(
            ListenableBuilder(
              listenable: stack.controller,
              builder: (context, _) => ConversationScreen(
                conversation: stack.controller.activeConversation,
                timeline: stack.controller.activeTimeline,
                isWorking: stack.controller.isActiveConversationWorking,
                now: stack.clock.now(),
                liveActivitySteps: stack.controller.activeLiveActivitySteps,
                activePrompt: stack.controller.activePrompt,
                isRespondingToPrompt: stack.controller.isActivePromptResponding,
                promptError: stack.controller.promptError,
                onOpenMenu: () {},
                onStartNewConversation: () {},
                onSubmitMessage: stack.controller.submitMessage,
                onRespondToPrompt: stack.controller.respondToPrompt,
                loadActivitySteps: stack.controller.loadActivitySteps,
              ),
            ),
          ),
        );
        await tester.pump();

        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: DateTime.utc(2026, 12, 12, 10),
          ),
        );
        stack.gatewayClient.emitEvent(
          ChatPromptEvent(
            ChatActivePrompt(
              promptId: 'clarify:q1',
              conversationId: 'conv-1',
              kind: ChatPromptKind.question,
              timestamp: DateTime.utc(2026, 12, 12, 10),
              question: ChatQuestionPrompt(
                question: 'Which time?',
                choices: const [
                  ChatPromptChoice(label: '7:30 PM', recommended: true),
                  ChatPromptChoice(label: '8:00 PM'),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        stack.clock.advance(const Duration(seconds: 4));
        await tester.tap(
          find.byKey(const ValueKey<String>('question-choice-0')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          find.byKey(const ValueKey<String>('prompt-panel')),
          findsNothing,
        );
        expect(find.byType(ChatComposer), findsOneWidget);

        stack.gatewayClient.emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'conv-1',
              serverMessageId: 10,
              role: ChatMessageRole.assistant,
              content: 'Booked Via Tessa at 7:30 PM.',
              createdAt: DateTime.utc(2026, 12, 12, 10, 0, 5),
              steps: const [
                ActivityStep(
                  stepId: 'clarify:q1',
                  kind: ActivityStepKind.tool,
                  status: ActivityStepStatus.completed,
                  durationMs: 4000,
                  toolName: 'clarify',
                  arguments: '{"question":"Which time?"}',
                  result: '{"answer":"7:30 PM"}',
                ),
              ],
            ),
          ),
        );
        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.finished,
            timestamp: DateTime.utc(2026, 12, 12, 10, 0, 5),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Done · 1 step'));
        await settleLiveStreams(tester);

        expect(find.text('Asked you'), findsOneWidget);
        expect(find.text('Which time? 7:30 PM'), findsOneWidget);
        expect(find.text('4.0s'), findsOneWidget);

        await tester.tap(find.text('Which time? 7:30 PM'));
        await tester.pumpAndSettle();

        expect(find.text('Question'), findsOneWidget);
        expect(find.text('Which time?'), findsOneWidget);
        expect(find.text('Answer'), findsOneWidget);
        expect(find.text('7:30 PM'), findsOneWidget);
      },
    );
  });
}
