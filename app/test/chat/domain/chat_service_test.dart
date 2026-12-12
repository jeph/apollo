import 'dart:math';

import 'package:apollo/chat/data/random_chat_id_generator.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';
import '../../support/pairing_fakes.dart';

ChatGatewayTarget _buildTarget() {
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
  group('RandomChatIdGenerator', () {
    test(
      'should generate valid unique UUIDv4 conversation and message IDs',
      () {
        final generator = RandomChatIdGenerator(random: Random(42));
        final uuidPattern = RegExp(
          '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
          r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        );

        final ids = <String>{};
        for (var i = 0; i < 20; i++) {
          final convId = generator.nextConversationId();
          final msgId = generator.nextClientMessageId();
          expect(uuidPattern.hasMatch(convId), isTrue);
          expect(uuidPattern.hasMatch(msgId), isTrue);
          expect(validateConversationId(convId), equals(convId));
          expect(validateClientMessageId(msgId), equals(msgId));
          ids
            ..add(convId)
            ..add(msgId);
        }
        expect(ids.length, equals(40));
      },
    );
  });

  group('mergeConversationTimeline', () {
    test('should omit outbox rows whose clientMessageId already appears in '
        'persisted messages', () {
      final ts = DateTime.utc(2026, 12, 10, 19);
      final persisted = ChatMessage(
        localId: 1,
        conversationId: 'conv-1',
        serverMessageId: 1,
        clientMessageId: 'msg-1',
        role: ChatMessageRole.user,
        content: 'Already synced',
        createdAt: ts,
      );
      final duplicateOutbox = OutboxMessage(
        clientMessageId: 'msg-1',
        conversationId: 'conv-1',
        text: 'Already synced',
        createdAt: ts,
        updatedAt: ts,
      );
      final stillQueued = OutboxMessage(
        clientMessageId: 'msg-2',
        conversationId: 'conv-1',
        text: 'Still pending',
        createdAt: ts.add(const Duration(seconds: 5)),
        updatedAt: ts.add(const Duration(seconds: 5)),
      );

      final timeline = mergeConversationTimeline(
        messages: [persisted],
        outbox: [duplicateOutbox, stillQueued],
      );

      expect(
        timeline,
        equals([
          PersistedMessageEntry(persisted),
          OutboxMessageEntry(stillQueued),
        ]),
      );
    });
  });

  group('ChatService', () {
    test(
      'should enqueue with client-generated IDs, dispatch over gateway, track '
      'turn activity, and reconcile incoming messages',
      () async {
        final stack = TestChatStack.create();
        addTearDown(stack.dispose);

        await stack.service.connect(_buildTarget());
        final turnSequence = expectLater(
          stack.service.watchActiveTurnConversations(),
          emitsInOrder([
            {'conv-1'},
            <String>{},
          ]),
        );

        final queued = await stack.service.enqueueNewConversation(
          'Plan dinner on Saturday 🍝',
        );
        await stack.service.dispatchOutboxMessage(queued);
        expect(
          stack.gatewayClient.sentMessages,
          equals(const [
            RecordedChatSend(
              conversationId: 'conv-1',
              clientMessageId: 'msg-1',
              text: 'Plan dinner on Saturday 🍝',
            ),
          ]),
        );

        stack.clock.advance(const Duration(seconds: 2));
        final userTime = stack.clock.now();
        final assistantTime = userTime.add(const Duration(seconds: 1));
        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              timestamp: userTime,
              clientMessageId: 'msg-1',
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 1,
                clientMessageId: 'msg-1',
                role: ChatMessageRole.user,
                content: 'Plan dinner on Saturday 🍝',
                createdAt: userTime,
              ),
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 2,
                role: ChatMessageRole.assistant,
                content: 'Three great pasta spots nearby.',
                createdAt: assistantTime,
              ),
            ),
          )
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.finished,
              timestamp: userTime.add(const Duration(seconds: 2)),
              clientMessageId: 'msg-1',
            ),
          );

        await turnSequence;

        expect(await stack.outbox.findByClientMessageId('msg-1'), isNull);
        final storedMessages = await stack.messages.listByConversation(
          'conv-1',
        );
        expect(
          storedMessages,
          equals([
            ChatMessage(
              localId: storedMessages[0].localId,
              conversationId: 'conv-1',
              serverMessageId: 1,
              clientMessageId: 'msg-1',
              role: ChatMessageRole.user,
              content: 'Plan dinner on Saturday 🍝',
              createdAt: userTime,
            ),
            ChatMessage(
              localId: storedMessages[1].localId,
              conversationId: 'conv-1',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Three great pasta spots nearby.',
              createdAt: assistantTime,
            ),
          ]),
        );
      },
    );

    test(
      'should return outbox message to pending when gateway is unavailable',
      () async {
        final stack = TestChatStack.create(
          sendError: const ChatGatewayUnavailableException('relay down'),
        );
        addTearDown(stack.dispose);

        final queued = await stack.service.enqueueNewConversation(
          'Offline prompt',
        );
        await stack.service.dispatchOutboxMessage(queued);

        final afterOffline = await stack.outbox.findByClientMessageId(
          queued.clientMessageId,
        );
        expect(
          afterOffline,
          equals(
            OutboxMessage(
              clientMessageId: queued.clientMessageId,
              conversationId: queued.conversationId,
              text: 'Offline prompt',
              createdAt: queued.createdAt,
              updatedAt: stack.clock.now(),
              attemptCount: 1,
            ),
          ),
        );
      },
    );

    test('should mark outbox message failed when send is rejected', () async {
      final stack = TestChatStack.create(
        sendError: const ChatSendRejectedException('message rejected'),
      );
      addTearDown(stack.dispose);

      final queued = await stack.service.enqueueNewConversation(
        'Rejected prompt',
      );
      await stack.service.dispatchOutboxMessage(queued);

      final afterReject = await stack.outbox.findByClientMessageId(
        queued.clientMessageId,
      );
      expect(
        afterReject,
        equals(
          OutboxMessage(
            clientMessageId: queued.clientMessageId,
            conversationId: queued.conversationId,
            text: 'Rejected prompt',
            status: OutboxMessageStatus.failed,
            createdAt: queued.createdAt,
            updatedAt: stack.clock.now(),
            attemptCount: 1,
            errorMessage: 'message rejected',
          ),
        ),
      );
    });

    test('should accumulate deltas, replace on reset catch-up, reconcile on '
        'final assistant message, and ignore late deltas', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      final t0 = stack.clock.now();
      final t1 = t0.add(const Duration(milliseconds: 100));
      final t2 = t0.add(const Duration(milliseconds: 200));
      final t3 = t0.add(const Duration(milliseconds: 300));
      final t4 = t0.add(const Duration(milliseconds: 400));

      final draftSnapshots = <Map<String, StreamingDraft>>[];
      final sub = stack.service.watchStreamingDrafts().listen(
        draftSnapshots.add,
      );
      addTearDown(sub.cancel);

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
            delta: 'Hello ',
            timestamp: t1,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: '🌍 café',
            timestamp: t2,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Hello 🌍 café — synced',
            timestamp: t3,
            reset: true,
          ),
        )
        ..emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'conv-1',
              serverMessageId: 10,
              role: ChatMessageRole.assistant,
              content: 'Hello 🌍 café — synced',
              createdAt: t4,
            ),
          ),
        )
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.finished,
            timestamp: t4,
            clientMessageId: 'msg-1',
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'late trailing chunk',
            timestamp: t4.add(const Duration(milliseconds: 50)),
          ),
        );

      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        draftSnapshots,
        equals([
          {
            'conv-1': StreamingDraft(
              conversationId: 'conv-1',
              text: 'Hello ',
              updatedAt: t1,
            ),
          },
          {
            'conv-1': StreamingDraft(
              conversationId: 'conv-1',
              text: 'Hello 🌍 café',
              updatedAt: t2,
            ),
          },
          {
            'conv-1': StreamingDraft(
              conversationId: 'conv-1',
              text: 'Hello 🌍 café — synced',
              updatedAt: t3,
            ),
          },
          <String, StreamingDraft>{},
        ]),
      );
      expect(stack.service.streamingDrafts, isEmpty);
      expect(stack.service.activeTurnConversations, isEmpty);
    });

    test('should clear active turns and streaming drafts when gateway drops '
        'mid-turn and restore cleanly on reconnect catch-up', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      final t0 = stack.clock.now();
      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Before drop',
            timestamp: t0,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stack.service.activeTurnConversations, equals({'conv-1'}));
      expect(
        stack.service.streamingDrafts['conv-1']?.text,
        equals('Before drop'),
      );

      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stack.service.activeTurnConversations, isEmpty);
      expect(stack.service.streamingDrafts, isEmpty);

      stack.gatewayClient
        ..emitConnectionState(ChatGatewayConnectionState.connected)
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0.add(const Duration(seconds: 1)),
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Before drop + catch-up',
            timestamp: t0.add(const Duration(seconds: 1)),
            reset: true,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stack.service.activeTurnConversations, equals({'conv-1'}));
      expect(
        stack.service.streamingDrafts['conv-1']?.text,
        equals('Before drop + catch-up'),
      );
    });

    test('should send stopTurn, clear stale state when server reports '
        'stopped false, and reset stopping flag on error', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      final t0 = stack.clock.now();
      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Streaming...',
            timestamp: t0,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      stack.gatewayClient.stopError = const ChatGatewayUnavailableException(
        'temporary drop',
      );
      await expectLater(
        stack.service.stopTurn('conv-1'),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      expect(stack.service.stoppingConversations, isEmpty);
      expect(stack.service.activeTurnConversations, equals({'conv-1'}));

      stack.gatewayClient
        ..stopError = null
        ..stopResult = false;
      final stopped = await stack.service.stopTurn('conv-1');
      expect(stopped, isFalse);
      expect(stack.gatewayClient.stopRequests, equals(['conv-1', 'conv-1']));
      expect(stack.service.activeTurnConversations, isEmpty);
      expect(stack.service.streamingDrafts, isEmpty);
    });

    test('should sync conversations on connect, apply live conversation '
        'events, and support rename and delete RPCs', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      final t0 = stack.clock.now();

      stack.gatewayClient.syncedConversations = [
        ChatConversationSummary(
          conversationId: 'conv-synced',
          title: 'Dinner on Saturday',
          titleSource: ChatConversationTitleSource.llm,
          latestMessageId: 4,
          createdAt: t0.subtract(const Duration(hours: 2)),
          updatedAt: t0.subtract(const Duration(minutes: 5)),
        ),
      ];
      final deletedEvents = <String>[];
      final sub = stack.service.watchDeletedConversations().listen(
        deletedEvents.add,
      );
      addTearDown(sub.cancel);

      await stack.service.connect(_buildTarget());

      expect(stack.gatewayClient.syncCount, equals(1));
      final synced = await stack.conversations.findById('conv-synced');
      expect(synced!.title, equals('Dinner on Saturday'));

      final receipt = await stack.service.renameConversation(
        conversationId: 'conv-synced',
        rawTitle: '  Saturday   Dinner 🍝 ',
      );
      expect(receipt.title, equals('Saturday Dinner 🍝'));
      expect(
        stack.gatewayClient.renameRequests,
        equals([
          const RecordedChatRename(
            conversationId: 'conv-synced',
            title: 'Saturday Dinner 🍝',
          ),
        ]),
      );
      expect(
        (await stack.conversations.findById('conv-synced'))!.title,
        equals('Saturday Dinner 🍝'),
      );

      stack.gatewayClient.emitEvent(
        ChatConversationEvent(
          conversationId: 'conv-synced',
          action: ChatConversationAction.updated,
          title: 'Renamed remotely',
          titleSource: ChatConversationTitleSource.user,
          updatedAt: t0,
          timestamp: t0,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        (await stack.conversations.findById('conv-synced'))!.title,
        equals('Renamed remotely'),
      );

      stack.gatewayClient.deleteError = const ChatConversationConflictException(
        'cannot delete while Hermes is responding',
      );
      await expectLater(
        stack.service.deleteConversation('conv-synced'),
        throwsA(isA<ChatConversationConflictException>()),
      );
      expect(await stack.conversations.findById('conv-synced'), isNotNull);

      stack.gatewayClient.deleteError = null;
      final deleted = await stack.service.deleteConversation('conv-synced');
      expect(deleted, isTrue);
      expect(await stack.conversations.findById('conv-synced'), isNull);
      expect(deletedEvents, equals(['conv-synced']));
    });
  });
}
