import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

ChatGatewayTarget _gatewayTarget() {
  return ChatGatewayTarget(
    relayUri: Uri.parse('wss://relay.example.com'),
    mailboxId: 'mailbox-1',
    deviceId: 'device-1',
    deviceSecret: Uint8List.fromList(List<int>.filled(32, 1)),
    pluginPublicKey: Uint8List.fromList(List<int>.filled(32, 2)),
  );
}

ChatActivePrompt _questionPrompt({
  required String promptId,
  required String question,
  String conversationId = 'conv-1',
  DateTime? timestamp,
  List<ChatPromptChoice> choices = const [
    ChatPromptChoice(label: '7:30 PM', recommended: true),
    ChatPromptChoice(label: '7:15 PM'),
  ],
  bool multiSelect = false,
}) {
  return ChatActivePrompt(
    promptId: promptId,
    conversationId: conversationId,
    kind: ChatPromptKind.question,
    timestamp: timestamp ?? DateTime.utc(2026, 12, 12, 18),
    question: ChatQuestionPrompt(
      question: question,
      choices: choices,
      multiSelect: multiSelect,
    ),
  );
}

ChatActivePrompt _approvalPrompt({
  String promptId = 'approval:req-1',
  String conversationId = 'conv-1',
  DateTime? timestamp,
  String command = 'rm -rf /volume1/backups/2025-11-*',
  String? reason = 'recursive delete',
}) {
  return ChatActivePrompt(
    promptId: promptId,
    conversationId: conversationId,
    kind: ChatPromptKind.approval,
    timestamp: timestamp ?? DateTime.utc(2026, 12, 12, 18),
    approval: ChatApprovalPrompt(
      command: command,
      reason: reason,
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
      timeoutSeconds: 300,
    ),
  );
}

void main() {
  group('ChatService prompt handling and answered activity steps', () {
    test(
      'should retain an unchanged question until a closure arrives during sync',
      () async {
        final prompt = _questionPrompt(
          promptId: 'clarify:q1',
          question: 'Which day?',
        );
        final stack = await TestChatStack.open(syncedPrompts: [prompt]);
        addTearDown(stack.dispose);
        await stack.service.connect(_gatewayTarget());
        await stack.service.syncConversations();
        expect(stack.service.openPrompts, {
          'conv-1': [prompt],
        });
        final pending = stack.gatewayClient.pendingSync =
            Completer<ChatSyncSnapshot>();
        final syncing = stack.service.syncConversations();
        final cleared = stack.service.watchOpenPrompts().firstWhere(
          (prompts) => prompts.isEmpty,
        );
        stack.gatewayClient.emitEvent(
          ChatPromptClosedEvent(
            promptId: prompt.promptId,
            conversationId: 'conv-1',
            kind: ChatPromptKind.question,
            reason: ChatPromptCloseReason.answered,
            timestamp: stack.clock.now(),
          ),
        );
        await cleared;
        pending.complete(
          ChatSyncSnapshot(conversations: const [], prompts: [prompt]),
        );
        await syncing;
        expect(stack.service.openPrompts, isEmpty);
      },
    );
    test(
      'should replace umbrella clarify step with per-question answered steps '
      'and persist them on the assistant reply',
      () async {
        final stack = await TestChatStack.open(
          initialTime: DateTime.utc(2026, 12, 12, 18),
        );
        addTearDown(stack.dispose);
        await stack.service.connect(_gatewayTarget());

        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: DateTime.utc(2026, 12, 12, 18),
          ),
        );
        stack.gatewayClient.emitEvent(
          ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'call_clarify_1',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.running,
              timestamp: DateTime.utc(2026, 12, 12, 18, 0, 1),
              toolName: 'clarify',
              arguments: '{"question":"How many people?"}',
            ),
          ),
        );
        stack.gatewayClient.emitEvent(
          ChatPromptEvent(
            _questionPrompt(
              promptId: 'clarify:q1',
              question: 'How many people?',
              timestamp: DateTime.utc(2026, 12, 12, 18, 0, 2),
            ),
          ),
        );
        await pumpEventQueue();

        stack.clock.advance(const Duration(seconds: 8));
        await stack.service.respondToPrompt(
          promptId: 'clarify:q1',
          response: const ChatFreeTextResponse('Four'),
        );

        stack.gatewayClient.emitEvent(
          ChatPromptEvent(
            _questionPrompt(
              promptId: 'clarify:q2',
              question: 'Which time?',
              timestamp: DateTime.utc(2026, 12, 12, 18, 0, 10),
            ),
          ),
        );
        await pumpEventQueue();

        stack.clock.advance(const Duration(seconds: 4));
        await stack.service.respondToPrompt(
          promptId: 'clarify:q2',
          response: const ChatSingleChoiceResponse('7:30 PM'),
        );

        stack.gatewayClient.emitEvent(
          ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'call_clarify_1',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.completed,
              timestamp: DateTime.utc(2026, 12, 12, 18, 0, 15),
              toolName: 'clarify',
              result: '{"answers":["Four","7:30 PM"]}',
            ),
          ),
        );
        stack.gatewayClient.emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'conv-1',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Booked Via Tessa for four at 7:30 PM.',
              createdAt: DateTime.utc(2026, 12, 12, 18, 0, 16),
            ),
          ),
        );
        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.finished,
            timestamp: DateTime.utc(2026, 12, 12, 18, 0, 16),
          ),
        );
        await pumpEventQueue();

        final messages = await stack.messages.listByConversation('conv-1');
        expect(messages, hasLength(1));
        expect(
          await stack.messages.listSteps(messages.single.localId!),
          equals([
            ActivityStep(
              stepId: 'clarify:q1',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.completed,
              timestamp: DateTime.utc(2026, 12, 12, 18, 0, 2),
              durationMs: 6000,
              toolName: 'clarify',
              arguments: '{"question":"How many people?"}',
              result: '{"answer":"Four"}',
            ),
            ActivityStep(
              stepId: 'clarify:q2',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.completed,
              timestamp: DateTime.utc(2026, 12, 12, 18, 0, 10),
              durationMs: 2000,
              toolName: 'clarify',
              arguments: '{"question":"Which time?"}',
              result: '{"answer":"7:30 PM"}',
            ),
          ]),
        );
      },
    );

    test('should preserve a newly arrived follow-up prompt when an earlier '
        'respond RPC resolves afterward', () async {
      final respondCompleter = Completer<ChatRespondReceipt>();
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      stack.gatewayClient.onRespondToPrompt = (_) => respondCompleter.future;
      await stack.service.connect(_gatewayTarget());

      final firstPrompt = _questionPrompt(
        promptId: 'clarify:q1',
        question: 'First question?',
      );
      final secondPrompt = _questionPrompt(
        promptId: 'clarify:q2',
        question: 'Second question?',
      );
      stack.gatewayClient.emitEvent(ChatPromptEvent(firstPrompt));
      await pumpEventQueue();

      final respondFuture = stack.service.respondToPrompt(
        promptId: firstPrompt.promptId,
        response: const ChatSingleChoiceResponse('7:30 PM'),
      );
      stack.gatewayClient.emitEvent(ChatPromptEvent(secondPrompt));
      await pumpEventQueue();

      respondCompleter.complete(
        ChatRespondReceipt(
          accepted: true,
          promptId: 'clarify:q1',
          conversationId: 'conv-1',
          reason: ChatPromptCloseReason.answered,
        ),
      );
      await respondFuture;

      expect(stack.service.openPromptsFor('conv-1'), [secondPrompt]);
    });

    test(
      'should submit multi-select choices and record choices step',
      () async {
        final stack = await TestChatStack.open(
          initialTime: DateTime.utc(2026, 12, 12, 18, 0, 5),
        );
        addTearDown(stack.dispose);
        await stack.service.connect(_gatewayTarget());

        stack.gatewayClient.emitEvent(
          ChatPromptEvent(
            _questionPrompt(
              promptId: 'clarify:multi',
              question: 'What should the digest include?',
              multiSelect: true,
              choices: const [
                ChatPromptChoice(label: 'Calendar', recommended: true),
                ChatPromptChoice(label: 'Weather'),
              ],
            ),
          ),
        );
        await pumpEventQueue();

        final receipt = await stack.service.respondToPrompt(
          promptId: 'clarify:multi',
          response: ChatMultiChoiceResponse(const ['Calendar', 'Weather']),
        );

        expect(receipt?.accepted, isTrue);
        expect(stack.service.openPromptsFor('conv-1'), isEmpty);
        expect(
          stack.gatewayClient.promptResponses,
          equals([
            RecordedPromptResponse(
              promptId: 'clarify:multi',
              conversationId: 'conv-1',
              choices: const ['Calendar', 'Weather'],
            ),
          ]),
        );
        expect(
          jsonDecode(stack.service.liveActivitySteps['conv-1']!.single.result!),
          equals({
            'answer': 'Calendar, Weather',
            'choices': ['Calendar', 'Weather'],
          }),
        );
      },
    );

    test(
      'should submit skip response and record skipped clarify step',
      () async {
        final stack = await TestChatStack.open(
          initialTime: DateTime.utc(2026, 12, 12, 18, 0, 5),
        );
        addTearDown(stack.dispose);
        await stack.service.connect(_gatewayTarget());

        stack.gatewayClient.emitEvent(
          ChatPromptEvent(
            _questionPrompt(
              promptId: 'clarify:skip',
              question: 'Anything else?',
            ),
          ),
        );
        await pumpEventQueue();

        await stack.service.respondToPrompt(
          promptId: 'clarify:skip',
          response: const ChatSkipQuestionResponse(),
        );

        expect(
          stack.gatewayClient.promptResponses,
          equals([
            RecordedPromptResponse(
              promptId: 'clarify:skip',
              conversationId: 'conv-1',
              skip: true,
            ),
          ]),
        );
        expect(
          jsonDecode(stack.service.liveActivitySteps['conv-1']!.single.result!),
          equals({'answer': 'Skipped', 'skipped': true}),
        );
      },
    );

    test(
      'should submit approval decision while preserving running terminal step',
      () async {
        final stack = await TestChatStack.open(
          initialTime: DateTime.utc(2026, 12, 12, 18, 0, 5),
        );
        addTearDown(stack.dispose);
        await stack.service.connect(_gatewayTarget());

        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: DateTime.utc(2026, 12, 12, 18, 0, 4),
          ),
        );
        stack.gatewayClient.emitEvent(
          ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'call_term_1',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.running,
              timestamp: DateTime.utc(2026, 12, 12, 18, 0, 5),
              toolName: 'terminal',
              arguments: '{"command":"rm -rf /volume1/backups/2025-11-*"}',
            ),
          ),
        );
        stack.gatewayClient.emitEvent(ChatPromptEvent(_approvalPrompt()));
        await pumpEventQueue();

        await stack.service.respondToPrompt(
          promptId: 'approval:req-1',
          response: const ChatApprovalDecisionResponse(
            choice: 'once',
            label: 'Allow Once',
          ),
        );

        expect(
          stack.gatewayClient.promptResponses,
          equals([
            RecordedPromptResponse(
              promptId: 'approval:req-1',
              conversationId: 'conv-1',
              choice: 'once',
            ),
          ]),
        );
        final recordedSteps = stack.service.liveActivitySteps['conv-1']!;
        expect(
          recordedSteps.map((step) => step.stepId).toList(),
          equals(['call_term_1', 'approval:req-1']),
        );
        expect(
          jsonDecode(recordedSteps.last.result!),
          equals({'decision': 'Allow Once', 'choice': 'once'}),
        );
      },
    );

    test(
      'should restore waiting prompt on sync and mark turn active',
      () async {
        final syncedPrompt = _questionPrompt(
          promptId: 'clarify:synced',
          question: 'Which day?',
        );
        final stack = await TestChatStack.open(syncedPrompts: [syncedPrompt]);
        addTearDown(stack.dispose);

        await stack.service.connect(_gatewayTarget());

        expect(stack.service.openPromptsFor('conv-1'), [syncedPrompt]);
        expect(stack.service.activeTurnConversations, contains('conv-1'));
      },
    );

    test(
      'should await a reply during a turn except while Hermes awaits the user',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        await stack.service.connect(_gatewayTarget());
        final awaiting = <bool>[];
        Future<void> after(ChatGatewayEvent event) async {
          stack.gatewayClient.emitEvent(event);
          await pumpEventQueue();
          awaiting.add(stack.gatewayClient.awaitingReply);
        }

        final now = stack.clock.now();
        await after(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: now,
          ),
        );
        await after(ChatPromptEvent(_approvalPrompt()));
        await after(
          ChatPromptClosedEvent(
            promptId: 'approval:req-1',
            conversationId: 'conv-1',
            kind: ChatPromptKind.approval,
            reason: ChatPromptCloseReason.answered,
            timestamp: now,
          ),
        );
        await after(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.finished,
            timestamp: now,
          ),
        );

        expect(awaiting, [true, false, true, false]);
      },
    );

    test('should clear stale prompt when respond RPC returns conversation '
        'conflict', () async {
      final syncedPrompt = _approvalPrompt(promptId: 'approval:synced');
      final stack = await TestChatStack.open(syncedPrompts: [syncedPrompt]);
      addTearDown(stack.dispose);
      await stack.service.connect(_gatewayTarget());

      stack.gatewayClient.respondError =
          const ChatConversationConflictException('prompt already answered');
      final staleResult = await stack.service.respondToPrompt(
        promptId: syncedPrompt.promptId,
        response: const ChatApprovalDecisionResponse(
          choice: 'once',
          label: 'Allow Once',
        ),
      );

      expect(staleResult, isNull);
      expect(stack.service.openPromptsFor('conv-1'), isEmpty);
    });

    test(
      'should clear active prompt when prompt_closed event arrives',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        await stack.service.connect(_gatewayTarget());

        final livePrompt = _questionPrompt(
          promptId: 'clarify:remote',
          question: 'Pick one?',
        );
        stack.gatewayClient.emitEvent(ChatPromptEvent(livePrompt));
        await pumpEventQueue();
        expect(stack.service.openPromptsFor('conv-1'), [livePrompt]);

        stack.gatewayClient.emitEvent(
          ChatPromptClosedEvent(
            promptId: 'clarify:remote',
            conversationId: 'conv-1',
            kind: ChatPromptKind.question,
            reason: ChatPromptCloseReason.answered,
            timestamp: DateTime.utc(2026, 12, 12, 18, 1),
          ),
        );
        await pumpEventQueue();
        expect(stack.service.openPromptsFor('conv-1'), isEmpty);
      },
    );
  });

  group('Several prompts in one chat', () {
    final first = _approvalPrompt(promptId: 'approval:1', command: 'rm a');
    final second = _approvalPrompt(promptId: 'approval:2', command: 'rm b');
    final elsewhere = _approvalPrompt(
      promptId: 'approval:3',
      conversationId: 'conv-2',
    );
    const allow = ChatApprovalDecisionResponse(
      choice: 'once',
      label: 'Allow Once',
    );

    ChatPromptClosedEvent closed(ChatActivePrompt prompt) =>
        ChatPromptClosedEvent(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          kind: prompt.kind,
          reason: ChatPromptCloseReason.timedOut,
          timestamp: DateTime.utc(2026, 12, 12, 18, 1),
        );

    ChatTurnEvent turn(ChatTurnStatus status) => ChatTurnEvent(
      conversationId: 'conv-1',
      status: status,
      timestamp: DateTime.utc(2026, 12, 12, 18, 1),
    );

    Future<TestChatStack> open(List<ChatGatewayEvent> events) async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      await stack.service.connect(_gatewayTarget());
      events.forEach(stack.gatewayClient.emitEvent);
      await pumpEventQueue();
      return stack;
    }

    test('should all stay open, oldest first', () async {
      final stack = await open([
        ChatPromptEvent(first),
        ChatPromptEvent(elsewhere),
        ChatPromptEvent(second),
      ]);

      expect(stack.service.openPrompts, {
        'conv-1': [first, second],
        'conv-2': [elsewhere],
      });
    });

    for (final (:answered, :left) in [
      (answered: first, left: second),
      (answered: second, left: first),
    ]) {
      test('should leave ${left.promptId} open when ${answered.promptId} is '
          'answered', () async {
        final stack = await open([
          ChatPromptEvent(first),
          ChatPromptEvent(second),
        ]);

        await stack.service.respondToPrompt(
          promptId: answered.promptId,
          response: allow,
        );

        expect(stack.gatewayClient.promptResponses, [
          RecordedPromptResponse(
            promptId: answered.promptId,
            conversationId: 'conv-1',
            choice: 'once',
          ),
        ]);
        expect(stack.service.openPromptsFor('conv-1'), [left]);
      });
    }

    test('should not pass an answer on once its prompt has closed', () async {
      final stack = await open([
        ChatPromptEvent(first),
        ChatPromptEvent(second),
        closed(first),
      ]);

      final receipt = await stack.service.respondToPrompt(
        promptId: first.promptId,
        response: allow,
      );

      expect(receipt, isNull);
      expect(stack.gatewayClient.promptResponses, isEmpty);
      expect(stack.service.openPromptsFor('conv-1'), [second]);
    });

    test('should keep approvals but no question after the turn', () async {
      final question = _questionPrompt(
        promptId: 'clarify:q1',
        question: 'Which day?',
      );
      final stack = await open([
        turn(ChatTurnStatus.started),
        ChatPromptEvent(first),
        ChatPromptEvent(question),
        ChatPromptEvent(second),
        turn(ChatTurnStatus.finished),
      ]);

      expect(stack.service.openPromptsFor('conv-1'), [first, second]);
    });

    test('should not make Hermes look busy when no turn runs', () async {
      final stack = await open([ChatPromptEvent(first)]);
      expect(stack.service.activeTurnConversations, isEmpty);

      await stack.service.respondToPrompt(
        promptId: first.promptId,
        response: allow,
      );

      expect(stack.service.activeTurnConversations, isEmpty);
      expect(stack.service.liveActivitySteps, isEmpty);
    });

    test('should all go with their chat', () async {
      final stack = await open([
        ChatPromptEvent(first),
        ChatPromptEvent(elsewhere),
        ChatPromptEvent(second),
      ]);

      await stack.service.deleteConversation('conv-1');

      expect(stack.service.openPrompts, {
        'conv-2': [elsewhere],
      });
    });

    test('should stay in order over a lost connection', () async {
      final third = _approvalPrompt(promptId: 'approval:4', command: 'rm c');
      final stack = await open([
        ChatPromptEvent(first),
        ChatPromptEvent(second),
      ]);

      stack.gatewayClient
        ..syncedPrompts = [first, second, third]
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();
      expect(stack.service.openPrompts, isEmpty);
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.connected,
      );
      await pumpEventQueue();

      expect(stack.service.openPromptsFor('conv-1'), [first, second, third]);
    });

    test('should keep one that opens while another closes during the '
        'sync', () async {
      final stack = await open([ChatPromptEvent(first)]);
      final pending = stack.gatewayClient.pendingSync =
          Completer<ChatSyncSnapshot>();
      final syncing = stack.service.syncConversations();
      await pumpEventQueue();
      stack.gatewayClient
        ..emitEvent(ChatPromptEvent(second))
        ..emitEvent(closed(first));
      await pumpEventQueue();
      pending.complete(ChatSyncSnapshot(conversations: const []));
      await syncing;

      expect(stack.service.openPromptsFor('conv-1'), [second]);
    });
  });
}
