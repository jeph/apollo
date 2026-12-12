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
  });
}
