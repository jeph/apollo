import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/rpc/data/wire_mappers.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

ApolloDatabase _openInMemoryDb() => ApolloDatabase(NativeDatabase.memory());

void main() {
  group('RPC step event and history wire mappers', () {
    test(
      'should parse step server notifications for thought and tool kinds',
      () {
        final parsed = parseServerEvents(
          method: rpcEventStep,
          rawParams: {
            'conversation_id': 'conv-1',
            'step_id': 'tool-1',
            'kind': 'tool',
            'status': 'completed',
            'duration_ms': 1800,
            'text': null,
            'tool_name': 'web_search',
            'arguments': '{"query":"pasta"}',
            'result': '{"results":[]}',
            'error': null,
          },
        );

        expect(
          parsed.single,
          equals(
            const StepServerEvent(
              conversationId: 'conv-1',
              step: RpcActivityStep(
                stepId: 'tool-1',
                kind: RpcStepKind.tool,
                status: RpcStepStatus.completed,
                durationMs: 1800,
                toolName: 'web_search',
                arguments: '{"query":"pasta"}',
                result: '{"results":[]}',
              ),
            ),
          ),
        );

        final parsedThought = parseServerEvents(
          method: rpcEventStep,
          rawParams: {
            'conversation_id': 'conv-1',
            'step_id': 'thought-1',
            'kind': 'thought',
            'status': 'running',
            'duration_ms': null,
            'text': 'Checking nearby options…',
            'tool_name': null,
            'arguments': null,
            'result': null,
            'error': null,
          },
        );

        expect(
          parsedThought.single,
          equals(
            const StepServerEvent(
              conversationId: 'conv-1',
              step: RpcActivityStep(
                stepId: 'thought-1',
                kind: RpcStepKind.thought,
                status: RpcStepStatus.running,
                text: 'Checking nearby options…',
              ),
            ),
          ),
        );
      },
    );

    test('should parse streamed step text notifications', () {
      final parsed = parseServerEvents(
        method: rpcEventStepDelta,
        rawParams: {
          'conversation_id': 'conv-1',
          'step_id': 'reasoning-t-1-1',
          'delta': ' then compare 🚆 fares',
        },
      );

      expect(parsed, [
        const StepDeltaServerEvent(
          conversationId: 'conv-1',
          stepId: 'reasoning-t-1-1',
          delta: ' then compare 🚆 fares',
        ),
      ]);
    });

    test('should map history messages with persisted activity steps', () {
      final page = historyPageFromWire(
        HistoryResult.fromJson({
          'unchanged': false,
          'has_more': false,
          'messages': [
            {
              'message_id': 7,
              'role': 'assistant',
              'content': 'Done.',
              'timestamp_ms': 1700000002000,
              'client_message_id': null,
              'steps': [
                {
                  'step_id': 'thought-1',
                  'kind': 'thought',
                  'status': 'completed',
                  'duration_ms': 1200,
                  'text': 'Compare options',
                  'tool_name': null,
                  'arguments': null,
                  'result': null,
                  'error': null,
                },
                {
                  'step_id': 'tool-1',
                  'kind': 'tool',
                  'status': 'failed',
                  'duration_ms': 400,
                  'text': null,
                  'tool_name': 'terminal',
                  'arguments': '{"command":"ls"}',
                  'result': null,
                  'error': 'exit 2',
                },
              ],
            },
          ],
        }),
      );

      expect(
        page,
        equals(
          RpcHistoryPage(
            unchanged: false,
            hasMore: false,
            messages: [
              RpcMessage(
                messageId: 7,
                role: RpcMessageRole.assistant,
                content: 'Done.',
                timestampMs: 1700000002000,
                steps: const [
                  RpcActivityStep(
                    stepId: 'thought-1',
                    kind: RpcStepKind.thought,
                    status: RpcStepStatus.completed,
                    durationMs: 1200,
                    text: 'Compare options',
                  ),
                  RpcActivityStep(
                    stepId: 'tool-1',
                    kind: RpcStepKind.tool,
                    status: RpcStepStatus.failed,
                    durationMs: 400,
                    toolName: 'terminal',
                    arguments: '{"command":"ls"}',
                    error: 'exit 2',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    });
  });

  group('DriftMessageRepository activity steps storage', () {
    test(
      'should persist ordered steps, preserve on null-step upsert, replace on '
      'authoritative empty list, and cascade delete with message',
      () async {
        final db = _openInMemoryDb();
        addTearDown(db.close);
        final messages = DriftMessageRepository(db);
        final localStore = DriftChatLocalStore(db);

        final t0 = DateTime.utc(2026, 12, 10, 19, 26);
        await db.saveConversation(Conversation(id: 'conv-1', updatedAt: t0));

        final steps = [
          const ActivityStep(
            stepId: 'thought-1',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.completed,
            durationMs: 2500,
            text: 'Check local places 🍝',
          ),
          const ActivityStep(
            stepId: 'tool-1',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.completed,
            durationMs: 1200,
            toolName: 'web_search',
            arguments: '{"query":"pasta"}',
            result: '{"total":2}',
          ),
        ];

        final inserted = await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            serverMessageId: 10,
            role: ChatMessageRole.assistant,
            content: 'Found two places.',
            createdAt: t0.add(const Duration(seconds: 5)),
            steps: steps,
          ),
        );
        expect(inserted.stepCount, 2);
        expect(await messages.listSteps(inserted.localId!), equals(steps));

        final listed = await messages.listByConversation('conv-1');
        expect(listed.single, inserted);

        final paged = await messages.listPage('conv-1');
        expect(paged.single, inserted);

        final watched = await messages
            .watchByConversation('conv-1', limit: 50)
            .first;
        expect(watched.messages.single, inserted);

        final afterUnspecifiedUpdate = await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            serverMessageId: 10,
            role: ChatMessageRole.assistant,
            content: 'Found two places.',
            createdAt: t0.add(const Duration(seconds: 5)),
          ),
        );
        expect(afterUnspecifiedUpdate, inserted);

        await localStore.reconcileHistoryPage(
          conversationId: 'conv-1',
          beforeServerMessageId: null,
          hasMore: false,
          messages: [
            IncomingChatMessage(
              conversationId: 'conv-1',
              serverMessageId: 10,
              role: ChatMessageRole.assistant,
              content: 'Found two places.',
              createdAt: t0.add(const Duration(seconds: 5)),
              steps: const [],
            ),
          ],
        );
        final cleared = await messages.listByConversation('conv-1');
        expect(cleared.single.steps, isEmpty);

        await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            serverMessageId: 10,
            role: ChatMessageRole.assistant,
            content: 'Found two places.',
            createdAt: t0.add(const Duration(seconds: 5)),
            steps: steps,
          ),
        );
        await localStore.deleteConversation('conv-1');
        final remainingStepRows = await db.select(db.activityStepsTable).get();
        expect(remainingStepRows, isEmpty);
      },
    );
  });

  group('ChatService live and persisted activity steps lifecycle', () {
    Future<ChatMessage> cacheReply(TestChatStack stack) {
      final time = stack.clock.now();
      return stack.localStore.recordServerMessage(
        IncomingChatMessage(
          conversationId: 'cached',
          serverMessageId: 42,
          role: ChatMessageRole.assistant,
          content: 'Updated report',
          createdAt: time,
          steps: const [
            ActivityStep(
              stepId: 'saved',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.completed,
              toolName: 'run',
            ),
          ],
        ),
      );
    }

    test('should keep the server row when repairing an edited page', () async {
      final stack = await TestChatStack.open();
      final saved = await cacheReply(stack);

      await stack.localStore.reconcileHistoryPage(
        conversationId: 'cached',
        beforeServerMessageId: null,
        hasMore: false,
        messages: [
          IncomingChatMessage(
            conversationId: 'cached',
            serverMessageId: 42,
            role: ChatMessageRole.assistant,
            content: saved.content,
            createdAt: saved.createdAt,
            steps: const [],
          ),
        ],
      );

      expect(await stack.messages.listByConversation('cached'), [
        ChatMessage(
          localId: saved.localId,
          conversationId: 'cached',
          serverMessageId: 42,
          role: ChatMessageRole.assistant,
          content: saved.content,
          createdAt: saved.createdAt,
        ),
      ]);
      expect(await stack.db.select(stack.db.activityStepsTable).get(), isEmpty);
    });

    test(
      'should keep cached activity when the history fingerprint matches',
      () async {
        final stack = await TestChatStack.open();
        final db = stack.db;
        final saved = await cacheReply(stack);
        final time = stack.clock.now();
        stack.gatewayClient
          ..syncedConversations = [
            Conversation(id: 'cached', updatedAt: time, latestMessageId: 42),
          ]
          ..onFetchHistory = (request) async => ChatHistoryPage(
            unchanged: true,
            hasMore: false,
            messages: const [],
          );
        await stack.service.connect(testGatewayTarget());

        await stack.service.reconcileConversationOnOpen('cached');

        final shown = await stack.messages
            .watchByConversation('cached', limit: 50)
            .first;
        expect(shown.messages, [saved]);
        expect(
          (await db.select(db.activityStepsTable).get()).map(
            (row) => row.stepId,
          ),
          ['saved'],
        );
      },
    );

    test('should append streamed text to its live step and ignore text for '
        'unknown steps', () async {
      final stack = await TestChatStack.open();
      await stack.service.connect(testGatewayTarget());

      stack.gatewayClient
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(
          const ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'reasoning-1',
              kind: ActivityStepKind.thought,
              status: ActivityStepStatus.running,
              text: 'Compare',
            ),
          ),
        )
        ..emitEvent(
          const ChatStepDeltaEvent(
            conversationId: 'conv-1',
            stepId: 'reasoning-1',
            delta: ' both routes\n\n',
          ),
        )
        ..emitEvent(
          const ChatStepDeltaEvent(
            conversationId: 'conv-1',
            stepId: 'missing',
            delta: 'Dropped',
          ),
        )
        ..emitEvent(
          const ChatStepDeltaEvent(
            conversationId: 'conv-1',
            stepId: 'reasoning-1',
            delta: '日本 🚆',
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(stack.service.liveActivitySteps, {
        'conv-1': [
          const ActivityStep(
            stepId: 'reasoning-1',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.running,
            text: 'Compare both routes\n\n日本 🚆',
          ),
        ],
      });
    });

    test('should show a status outside of a turn only in a chat that '
        'exists', () async {
      final stack = await TestChatStack.open();
      final now = stack.clock.now();
      IncomingChatMessage status(String conversationId) => IncomingChatMessage(
        conversationId: conversationId,
        role: ChatMessageRole.assistant,
        content: '',
        createdAt: now,
        steps: const [
          ActivityStep(
            stepId: 'status-1',
            kind: ActivityStepKind.status,
            status: ActivityStepStatus.completed,
            text: '🌐 Network back',
          ),
        ],
      );
      await stack.service.connect(testGatewayTarget());
      await stack.localStore.recordServerMessage(
        IncomingChatMessage(
          conversationId: 'trip',
          serverMessageId: 1,
          role: ChatMessageRole.assistant,
          content: 'Done',
          createdAt: now,
        ),
      );
      final shown = <List<String>>[];
      final subscription = stack.service.watchRecordedMessages().listen(
        (message) => shown.add([message.conversationId, ...message.statuses]),
      );
      addTearDown(subscription.cancel);

      stack.gatewayClient
        ..emitEvent(ChatIncomingMessageEvent(status('deleted')))
        ..emitEvent(ChatIncomingMessageEvent(status('trip')));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(shown, [
        ['trip', '🌐 Network back'],
      ]);
      expect(await stack.conversations.findById('deleted'), isNull);
    });

    test('should keep the draft through a status and save it with the other '
        'steps of the reply', () async {
      final stack = await TestChatStack.open();
      final t0 = stack.clock.now();
      const search = ActivityStep(
        stepId: 'search',
        kind: ActivityStepKind.tool,
        status: ActivityStepStatus.completed,
        toolName: 'web_search',
      );
      const fallback = ActivityStep(
        stepId: 'status-1',
        kind: ActivityStepKind.status,
        status: ActivityStepStatus.completed,
        text: '⚠️ Model fallback',
      );
      await stack.service.connect(testGatewayTarget());
      stack.gatewayClient
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(const ChatStepEvent(conversationId: 'conv-1', step: search))
        ..emitEvent(
          const ChatDeltaEvent(conversationId: 'conv-1', delta: 'Three '),
        )
        ..emitEvent(
          const ChatStepEvent(conversationId: 'conv-1', step: fallback),
        )
        ..emitEvent(
          const ChatDeltaEvent(conversationId: 'conv-1', delta: 'spots'),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(stack.service.liveActivitySteps, {
        'conv-1': [search, fallback],
      });
      expect(stack.service.streamingDrafts['conv-1'], 'Three spots');

      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'conv-1',
            serverMessageId: 1,
            role: ChatMessageRole.assistant,
            content: 'Three spots',
            createdAt: t0.add(const Duration(seconds: 2)),
            steps: const [search, fallback],
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(stack.service.liveActivitySteps, isEmpty);
      expect(stack.service.streamingDrafts, isEmpty);
      final saved = await stack.messages.listByConversation('conv-1');
      expect(
        {
          for (final message in saved)
            message.content: await stack.messages.listSteps(message.localId!),
        },
        {
          'Three spots': [search, fallback],
        },
      );
    });

    test('should merge live step updates by stepId, save the steps of the '
        'reply, and clear live state on turn end or disconnect', () async {
      final stack = await TestChatStack.open();
      final t0 = stack.clock.now();
      await stack.service.connect(testGatewayTarget());

      stack.gatewayClient.emitEvent(
        const ChatStepEvent(
          conversationId: 'conv-1',
          step: ActivityStep(
            stepId: 'stray-step',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.completed,
            text: 'Ignored when no turn is active',
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(stack.service.liveActivitySteps, isEmpty);

      stack.gatewayClient
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(
          const ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'tool-1',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.running,
              toolName: 'web_search',
              arguments: '{"query":"pasta near home"}',
            ),
          ),
        )
        ..emitEvent(
          const ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'tool-1',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.completed,
              durationMs: 1800,
              toolName: 'web_search',
              result: '{"total":3}',
            ),
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final live = stack.service.liveActivitySteps['conv-1'];
      expect(live, isNotNull);
      expect(live!.length, equals(1));
      expect(live.single.status, equals(ActivityStepStatus.completed));
      expect(live.single.arguments, equals('{"query":"pasta near home"}'));
      expect(live.single.result, equals('{"total":3}'));
      expect(live.single.durationMs, equals(1800));

      stack.gatewayClient
        ..emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'conv-1',
              serverMessageId: 42,
              role: ChatMessageRole.assistant,
              content: 'Here are three pasta spots.',
              steps: live,
              createdAt: t0.add(const Duration(seconds: 4)),
            ),
          ),
        )
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.finished,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(stack.service.liveActivitySteps, isEmpty);
      final persisted = await stack.messages.listByConversation('conv-1');
      final steps = await stack.messages.listSteps(persisted.single.localId!);
      expect(steps.single.stepId, equals('tool-1'));
      expect(steps.single.arguments, equals('{"query":"pasta near home"}'));

      stack.gatewayClient
        ..emitEvent(
          const ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
          ),
        )
        ..emitEvent(
          const ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'tool-2',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.running,
              toolName: 'terminal',
            ),
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(stack.service.liveActivitySteps['conv-1']?.length, equals(1));

      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(stack.service.liveActivitySteps, isEmpty);
    });
  });
}
