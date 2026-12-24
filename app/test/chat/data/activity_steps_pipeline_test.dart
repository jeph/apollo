import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_conversation_repository.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/rpc/data/wire_mappers.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';
import '../../support/pairing_fakes.dart';

ApolloDatabase _openInMemoryDb() => ApolloDatabase(NativeDatabase.memory());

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
            'timestamp_ms': 1700000001000,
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
                timestampMs: 1700000001000,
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
            'timestamp_ms': 1700000000500,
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
                timestampMs: 1700000000500,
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
          'conversation_id': 'conv-1',
          'unchanged': false,
          'has_more': false,
          'fingerprint': 'v2:abc',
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
                  'timestamp_ms': 1700000001000,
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
                  'timestamp_ms': 1700000001500,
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
            conversationId: 'conv-1',
            unchanged: false,
            hasMore: false,
            fingerprint: 'v2:abc',
            messages: [
              RpcHistoryMessage(
                messageId: 7,
                role: RpcMessageRole.assistant,
                content: 'Done.',
                timestampMs: 1700000002000,
                steps: const [
                  RpcActivityStep(
                    stepId: 'thought-1',
                    kind: RpcStepKind.thought,
                    status: RpcStepStatus.completed,
                    timestampMs: 1700000001000,
                    durationMs: 1200,
                    text: 'Compare options',
                  ),
                  RpcActivityStep(
                    stepId: 'tool-1',
                    kind: RpcStepKind.tool,
                    status: RpcStepStatus.failed,
                    timestampMs: 1700000001500,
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
        final conversations = DriftConversationRepository(db);
        final messages = DriftMessageRepository(db);
        final outbox = DriftOutboxRepository(db);
        final localStore = DriftChatLocalStore(
          db,
          messages: messages,
          outbox: outbox,
        );

        final t0 = DateTime.utc(2026, 12, 10, 19, 26);
        await conversations.upsert(
          Conversation(id: 'conv-1', createdAt: t0, updatedAt: t0),
        );

        final steps = [
          ActivityStep(
            stepId: 'thought-1',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.completed,
            timestamp: t0,
            durationMs: 2500,
            text: 'Check local places 🍝',
          ),
          ActivityStep(
            stepId: 'tool-1',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.completed,
            timestamp: t0.add(const Duration(seconds: 3)),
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
        expect(inserted.steps, equals(steps));

        final listed = await messages.listByConversation('conv-1');
        expect(listed.single.steps, equals(steps));

        final paged = await messages.listPage('conv-1');
        expect(paged.single.steps, equals(steps));

        final watched = await messages
            .watchByConversation('conv-1', limit: 50)
            .first;
        expect(watched.messages.single.steps, equals(steps));

        final afterUnspecifiedUpdate = await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            serverMessageId: 10,
            role: ChatMessageRole.assistant,
            content: 'Found two places.',
            createdAt: t0.add(const Duration(seconds: 5)),
          ),
        );
        expect(afterUnspecifiedUpdate.steps, equals(steps));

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
          steps: [
            ActivityStep(
              stepId: 'saved',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.completed,
              timestamp: time,
              toolName: 'run',
            ),
          ],
        ),
      );
    }

    test('should keep the server row when repairing an edited page', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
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
        addTearDown(stack.dispose);
        final db = stack.db;
        final saved = await cacheReply(stack);
        final time = stack.clock.now();
        stack.gatewayClient
          ..syncedConversations = [
            ChatConversationSummary(
              conversationId: 'cached',
              createdAt: time,
              updatedAt: time,
              latestMessageId: 42,
            ),
          ]
          ..onFetchHistory = (request) async => ChatHistoryPage(
            conversationId: 'cached',
            unchanged: true,
            hasMore: false,
            fingerprint: request.fingerprint!,
            messages: const [],
          );
        await stack.service.connect(_buildGatewayTarget());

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
      addTearDown(stack.dispose);
      final t0 = stack.clock.now();
      await stack.service.connect(_buildGatewayTarget());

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
              stepId: 'reasoning-1',
              kind: ActivityStepKind.thought,
              status: ActivityStepStatus.running,
              timestamp: t0,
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
          ActivityStep(
            stepId: 'reasoning-1',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.running,
            timestamp: t0,
            text: 'Compare both routes\n\n日本 🚆',
          ),
        ],
      });
    });

    test(
      'should merge live step updates by stepId, attach them to assistant '
      'messages on arrival, and clear live state on turn end or disconnect',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final t0 = stack.clock.now();
        await stack.service.connect(_buildGatewayTarget());

        stack.gatewayClient.emitEvent(
          ChatStepEvent(
            conversationId: 'conv-1',
            step: ActivityStep(
              stepId: 'stray-step',
              kind: ActivityStepKind.thought,
              status: ActivityStepStatus.completed,
              timestamp: t0,
              text: 'Ignored when no turn is active',
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(stack.service.liveActivitySteps, isEmpty);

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
          )
          ..emitEvent(
            ChatStepEvent(
              conversationId: 'conv-1',
              step: ActivityStep(
                stepId: 'tool-1',
                kind: ActivityStepKind.tool,
                status: ActivityStepStatus.completed,
                timestamp: t0.add(const Duration(seconds: 3)),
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
                createdAt: t0.add(const Duration(seconds: 4)),
              ),
            ),
          )
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.finished,
              timestamp: t0.add(const Duration(seconds: 4)),
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(stack.service.liveActivitySteps, isEmpty);
        final persisted = await stack.messages.listByConversation('conv-1');
        expect(persisted.single.steps.length, equals(1));
        expect(persisted.single.steps.single.stepId, equals('tool-1'));
        expect(
          persisted.single.steps.single.arguments,
          equals('{"query":"pasta near home"}'),
        );

        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              timestamp: t0.add(const Duration(seconds: 10)),
            ),
          )
          ..emitEvent(
            ChatStepEvent(
              conversationId: 'conv-1',
              step: ActivityStep(
                stepId: 'tool-2',
                kind: ActivityStepKind.tool,
                status: ActivityStepStatus.running,
                timestamp: t0.add(const Duration(seconds: 11)),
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
      },
    );
  });
}
