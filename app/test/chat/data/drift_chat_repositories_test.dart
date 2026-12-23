import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_conversation_repository.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _utc(int seconds) => DateTime.fromMillisecondsSinceEpoch(
  1700000000000 + seconds * 1000,
  isUtc: true,
);

void main() {
  late ApolloDatabase db;
  late DriftConversationRepository conversations;
  late DriftMessageRepository messages;
  late DriftOutboxRepository outbox;
  late DriftChatLocalStore localStore;

  setUp(() {
    db = ApolloDatabase(NativeDatabase.memory());
    conversations = DriftConversationRepository(db);
    messages = DriftMessageRepository(db);
    outbox = DriftOutboxRepository(db);
    localStore = DriftChatLocalStore(db, messages: messages, outbox: outbox);
  });

  tearDown(() async {
    await db.close();
  });

  group('DriftConversationRepository', () {
    test('should upsert, order by updatedAt descending, update title, and '
        'track monotonic read watermarks', () async {
      await conversations.upsertAll([
        Conversation(
          id: 'conv-older',
          title: 'Older thread',
          emoji: '📚',
          latestMessageId: 5,
          latestMessagePreview: 'Old preview',
          createdAt: _utc(10),
          updatedAt: _utc(20),
        ),
        Conversation(
          id: 'conv-newer',
          title: 'Newer thread',
          latestMessageId: 12,
          latestMessagePreview: 'New preview',
          createdAt: _utc(15),
          updatedAt: _utc(30),
        ),
      ]);

      final listed = await conversations.listAll();
      expect(listed.map((c) => c.id), equals(['conv-newer', 'conv-older']));
      expect(listed.first.hasUnread, isTrue);

      await conversations.updateTitle(
        'conv-older',
        title: 'Renamed 🚀',
        updatedAt: _utc(40),
      );
      await conversations.markRead('conv-older', lastReadMessageId: 5);
      await conversations.markRead('conv-older', lastReadMessageId: 2);

      final updated = await conversations.findById('conv-older');
      expect(
        updated,
        equals(
          Conversation(
            id: 'conv-older',
            title: 'Renamed 🚀',
            emoji: '📚',
            latestMessageId: 5,
            lastReadMessageId: 5,
            latestMessagePreview: 'Old preview',
            createdAt: _utc(10),
            updatedAt: _utc(40),
          ),
        ),
      );
      expect(updated!.hasUnread, isFalse);

      final reordered = await conversations.listAll();
      expect(reordered.map((c) => c.id), equals(['conv-older', 'conv-newer']));
    });

    test('should cascade delete cached messages when deleting a conversation '
        'while preserving outbox rows', () async {
      await messages.upsert(
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: 1,
          clientMessageId: 'msg-1',
          role: ChatMessageRole.user,
          content: 'Hello',
          createdAt: _utc(10),
        ),
      );
      await outbox.enqueue(
        OutboxMessage(
          clientMessageId: 'msg-outbox-1',
          conversationId: 'conv-1',
          text: 'Queued offline',
          createdAt: _utc(11),
          updatedAt: _utc(11),
        ),
      );

      await conversations.deleteById('conv-1');

      expect(await conversations.findById('conv-1'), isNull);
      expect(await messages.listByConversation('conv-1'), isEmpty);
      expect(await outbox.findByClientMessageId('msg-outbox-1'), isNotNull);
    });
  });

  group('DriftMessageRepository', () {
    test(
      'should reconcile client IDs without duplicating live messages',
      () async {
        final liveSnapshots = <MessageWindow>[];
        final sub = messages
            .watchByConversation('conv-1', limit: 50)
            .listen(liveSnapshots.add);
        addTearDown(sub.cancel);

        final pendingLocal = await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            clientMessageId: 'client-1',
            role: ChatMessageRole.user,
            content: 'First draft',
            createdAt: _utc(10),
          ),
        );
        await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            role: ChatMessageRole.assistant,
            content: 'Transient notice',
            createdAt: _utc(12),
          ),
        );
        final reconciled = await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            serverMessageId: 1,
            clientMessageId: 'client-1',
            role: ChatMessageRole.user,
            content: 'First draft',
            createdAt: _utc(10),
          ),
        );
        await messages.upsert(
          IncomingChatMessage(
            conversationId: 'conv-1',
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content: 'Persisted reply',
            createdAt: _utc(11),
          ),
        );

        expect(reconciled.localId, equals(pendingLocal.localId));

        final stored = await messages.listByConversation('conv-1');
        expect(stored.length, equals(3));
        expect(stored.map((m) => m.serverMessageId), equals([1, 2, null]));
        expect(
          stored.map((m) => m.content),
          equals(['First draft', 'Persisted reply', 'Transient notice']),
        );

        await Future<void>.delayed(Duration.zero);
        expect(liveSnapshots.last, MessageWindow(messages: stored));
      },
    );

    test('should keep slash replies between turns while preserving server '
        'order across clock changes', () async {
      await messages.upsertAll([
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: 1,
          role: ChatMessageRole.assistant,
          content: 'First reply',
          createdAt: _utc(10),
        ),
        IncomingChatMessage(
          conversationId: 'conv-1',
          role: ChatMessageRole.user,
          content: '/version',
          createdAt: _utc(10),
        ),
        IncomingChatMessage(
          conversationId: 'conv-1',
          role: ChatMessageRole.assistant,
          content: 'Hermes v1',
          createdAt: _utc(11),
        ),
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: 3,
          role: ChatMessageRole.assistant,
          content: 'Limit reached',
          createdAt: _utc(12),
        ),
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: 2,
          role: ChatMessageRole.user,
          content: 'Next turn',
          createdAt: _utc(13),
        ),
      ]);

      final timeline = await messages
          .watchByConversation('conv-1', limit: 50)
          .first;

      expect(timeline.messages.map((message) => message.content), [
        'First reply',
        '/version',
        'Hermes v1',
        'Next turn',
        'Limit reached',
      ]);
    });

    test('should not overwrite latest conversation preview or timestamp when '
        'backfilling older messages', () async {
      await messages.upsert(
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: 10,
          role: ChatMessageRole.assistant,
          content: 'Latest reply',
          createdAt: _utc(100),
        ),
      );

      await messages.upsertAll([
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'Very old prompt',
          createdAt: _utc(10),
        ),
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: 2,
          role: ChatMessageRole.assistant,
          content: 'Very old reply',
          createdAt: _utc(15),
        ),
      ]);

      final conversation = await conversations.findById('conv-1');
      expect(conversation!.latestMessageId, equals(10));
      expect(conversation.latestMessagePreview, equals('Latest reply'));
      expect(conversation.updatedAt, equals(_utc(100)));
    });

    test('should paginate persisted messages backward by serverMessageId in '
        'chronological ascending order', () async {
      await messages.upsertAll([
        for (var id = 1; id <= 7; id++)
          IncomingChatMessage(
            conversationId: 'conv-page',
            serverMessageId: id,
            role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
            content: 'Message #$id',
            createdAt: _utc(id),
          ),
      ]);

      final newestPage = await messages.listPage('conv-page', limit: 3);
      expect(newestPage.map((m) => m.serverMessageId), equals([5, 6, 7]));

      final middlePage = await messages.listPage(
        'conv-page',
        beforeServerMessageId: newestPage.first.serverMessageId,
        limit: 3,
      );
      expect(middlePage.map((m) => m.serverMessageId), equals([2, 3, 4]));

      final oldestPage = await messages.listPage(
        'conv-page',
        beforeServerMessageId: middlePage.first.serverMessageId,
        limit: 3,
      );
      expect(oldestPage.map((m) => m.serverMessageId), equals([1]));
    });

    group('reading saved history forward', () {
      IncomingChatMessage incoming(
        int? id, {
        String conversationId = 'trip',
        int? sentAt,
        List<ActivityStep> steps = const [],
        List<ChatAttachment> attachments = const [],
      }) => IncomingChatMessage(
        conversationId: conversationId,
        serverMessageId: id,
        role: ChatMessageRole.assistant,
        content: 'Reply $id',
        createdAt: _utc(sentAt ?? id!),
        steps: steps,
        attachments: attachments,
      );

      test('should return the messages closest after the cursor, oldest first, '
          'with their steps and attachments', () async {
        final steps = [
          ActivityStep(
            stepId: 'tool-1',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.completed,
            timestamp: _utc(29),
            durationMs: 1200,
            toolName: 'web_search',
            result: '{"total":2}',
          ),
        ];
        const attachments = [
          ChatAttachment(
            id: '0123456789abcdef0123456789abcdef',
            name: 'route.png',
            mimeType: 'image/png',
            sizeBytes: 42,
          ),
        ];
        await messages.upsertAll([incoming(50), incoming(40)]);
        final third = await messages.upsert(
          incoming(30, steps: steps, attachments: attachments),
        );
        final second = await messages.upsert(incoming(20));
        await messages.upsert(incoming(10));

        final page = await messages.listPage(
          'trip',
          afterServerMessageId: 10,
          limit: 2,
        );

        expect(page, [
          ChatMessage(
            localId: second.localId,
            conversationId: 'trip',
            serverMessageId: 20,
            role: ChatMessageRole.assistant,
            content: 'Reply 20',
            createdAt: _utc(20),
          ),
          ChatMessage(
            localId: third.localId,
            conversationId: 'trip',
            serverMessageId: 30,
            role: ChatMessageRole.assistant,
            content: 'Reply 30',
            createdAt: _utc(30),
            steps: steps,
            attachments: attachments,
          ),
        ]);
      });

      test('should return a short page when fewer messages remain', () async {
        await messages.upsertAll([incoming(10), incoming(20), incoming(30)]);

        final page = await messages.listPage(
          'trip',
          afterServerMessageId: 10,
          limit: 3,
        );

        expect(page.map((message) => message.serverMessageId), [20, 30]);
      });

      test('should return an empty page after the newest message', () async {
        await messages.upsertAll([incoming(10), incoming(20)]);

        final page = await messages.listPage('trip', afterServerMessageId: 20);

        expect(page, isEmpty);
      });

      test('should leave out messages from other chats', () async {
        await messages.upsertAll([
          incoming(10),
          incoming(20, conversationId: 'work'),
          incoming(30),
        ]);

        final page = await messages.listPage('trip', afterServerMessageId: 10);

        expect(page.map((message) => message.serverMessageId), [30]);
      });

      test('should leave out messages Hermes has not recorded', () async {
        await messages.upsertAll([
          incoming(10),
          incoming(null, sentAt: 15),
          incoming(20),
          incoming(null, sentAt: 25),
        ]);

        final page = await messages.listPage('trip', afterServerMessageId: 10);

        expect(page.map((message) => message.serverMessageId), [20]);
      });

      test('should reject a cursor in both directions', () async {
        await expectLater(
          messages.listPage(
            'trip',
            beforeServerMessageId: 30,
            afterServerMessageId: 10,
          ),
          throwsArgumentError,
        );
      });
    });

    group('oldest saved message', () {
      IncomingChatMessage incoming(int? id, {String conversationId = 'trip'}) =>
          IncomingChatMessage(
            conversationId: conversationId,
            serverMessageId: id,
            role: ChatMessageRole.user,
            content: 'Hello',
            createdAt: _utc(5),
          );

      test('should be the lowest server ID saved for the chat', () async {
        await messages.upsertAll([
          incoming(30),
          incoming(20),
          incoming(null),
          incoming(10, conversationId: 'work'),
        ]);

        expect(await messages.oldestServerMessageId('trip'), 20);
      });

      test('should be null when the chat has nothing saved', () async {
        await messages.upsert(incoming(10, conversationId: 'work'));

        expect(await messages.oldestServerMessageId('trip'), isNull);
      });

      test('should be null when Hermes has recorded nothing yet', () async {
        await messages.upsert(incoming(null));

        expect(await messages.oldestServerMessageId('trip'), isNull);
      });
    });

    test('should replace a server ID range and truncate after undo while '
        'preserving the shared read position', () async {
      await messages.upsertAll([
        for (var id = 1; id <= 4; id++)
          IncomingChatMessage(
            conversationId: 'conv-edit',
            serverMessageId: id,
            role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
            content: 'Original #$id',
            createdAt: _utc(id * 10),
          ),
      ]);
      await conversations.markRead('conv-edit', lastReadMessageId: 4);

      await messages.replaceServerRange(
        conversationId: 'conv-edit',
        minServerMessageId: 2,
        maxServerMessageId: 3,
        replacement: [
          IncomingChatMessage(
            conversationId: 'conv-edit',
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content: 'Compacted summary',
            createdAt: _utc(25),
          ),
        ],
      );

      final afterReplace = await messages.listByConversation('conv-edit');
      expect(afterReplace.map((m) => m.serverMessageId), equals([1, 2, 4]));
      expect(afterReplace[1].content, equals('Compacted summary'));

      await messages.deleteAfterServerMessageId(
        'conv-edit',
        serverMessageId: 2,
      );

      final afterUndo = await messages.listByConversation('conv-edit');
      expect(afterUndo.map((m) => m.serverMessageId), equals([1, 2]));
      final conv = await conversations.findById('conv-edit');
      expect(conv!.latestMessageId, equals(2));
      expect(conv.lastReadMessageId, equals(4));
      expect(conv.latestMessagePreview, equals('Compacted summary'));
    });
  });

  group('DriftMessageRepository search', () {
    IncomingChatMessage message(
      String conversationId,
      int id,
      String content, {
      List<String> steeringParts = const [],
    }) => IncomingChatMessage(
      conversationId: conversationId,
      serverMessageId: id,
      role: steeringParts.isEmpty
          ? ChatMessageRole.assistant
          : ChatMessageRole.user,
      content: content,
      steeringParts: steeringParts,
      createdAt: _utc(id),
    );

    test('should show each chat once at its newest match', () async {
      await messages.upsertAll([
        message('lease', 1, 'Your notice period is 30 days.'),
        message('lease', 2, 'The notice period is now 60 days.'),
        message('lease', 3, 'Anything else?'),
        message('gym', 4, 'They want notice before the next period.'),
      ]);

      expect(await messages.search('notice period'), [
        MessageMatch(
          conversationId: 'gym',
          messageId: 4,
          role: ChatMessageRole.assistant,
          sentAt: _utc(4),
          matchCount: 1,
          snippet: const [
            SnippetPart('They want '),
            SnippetPart('notice', isMatch: true),
            SnippetPart(' before the next '),
            SnippetPart('period', isMatch: true),
            SnippetPart('.'),
          ],
        ),
        MessageMatch(
          conversationId: 'lease',
          messageId: 2,
          role: ChatMessageRole.assistant,
          sentAt: _utc(2),
          matchCount: 2,
          snippet: const [
            SnippetPart('The '),
            SnippetPart('notice period', isMatch: true),
            SnippetPart(' is now 60 days.'),
          ],
        ),
      ]);
    });

    for (final (query, found) in [
      ('ÉCLAIR', ['bakery']),
      ('100%', ['sale']),
      ('second', ['steered']),
      ('n', <String>[]),
      ('%', <String>[]),
      ("' OR 1=1 --", <String>[]),
    ]) {
      test('should find $found for "$query"', () async {
        await messages.upsertAll([
          message('bakery', 1, 'One éclair please'),
          message('sale', 2, '100% off'),
          message(
            'steered',
            3,
            'First\nSecond',
            steeringParts: ['First', 'Second'],
          ),
        ]);

        final matches = await messages.search(query);

        expect([for (final match in matches) match.conversationId], found);
      });
    }

    test('should return every matching chat, newest first', () async {
      await messages.upsertAll([
        for (var id = 1; id <= 120; id++) message('chat-$id', id, 'needle'),
      ]);

      final matches = await messages.search('needle');

      expect(
        [for (final match in matches) match.conversationId],
        [for (var id = 120; id >= 1; id--) 'chat-$id'],
      );
    });
  });

  group('DriftOutboxRepository', () {
    test('should maintain FIFO order and transition through pending, sending, '
        'failed, and startup recovery states', () async {
      final first = OutboxMessage(
        clientMessageId: 'out-1',
        conversationId: 'conv-a',
        text: 'First message',
        createdAt: _utc(10),
        updatedAt: _utc(10),
      );
      final second = OutboxMessage(
        clientMessageId: 'out-2',
        conversationId: 'conv-b',
        text: 'Second message',
        createdAt: _utc(20),
        updatedAt: _utc(20),
      );
      await outbox.enqueue(second);
      await outbox.enqueue(first);

      expect(
        (await outbox.listPending()).map((m) => m.clientMessageId),
        equals(['out-1', 'out-2']),
      );

      await outbox.markSending('out-1', updatedAt: _utc(30));
      await outbox.markSending('out-2', updatedAt: _utc(31));
      await outbox.markFailed(
        'out-2',
        errorMessage: 'invalid_params: rejected',
        updatedAt: _utc(32),
      );

      final sendingFirst = await outbox.findByClientMessageId('out-1');
      expect(sendingFirst!.status, equals(OutboxMessageStatus.sending));
      expect(sendingFirst.attemptCount, equals(1));
      expect(sendingFirst.errorMessage, isNull);

      final failedSecond = await outbox.findByClientMessageId('out-2');
      expect(failedSecond!.status, equals(OutboxMessageStatus.failed));
      expect(failedSecond.attemptCount, equals(1));
      expect(failedSecond.errorMessage, equals('invalid_params: rejected'));

      final resetCount = await outbox.resetInFlightToPending(
        updatedAt: _utc(40),
      );
      expect(resetCount, equals(1));
      expect(
        (await outbox.findByClientMessageId('out-1'))!.status,
        equals(OutboxMessageStatus.pending),
      );
      expect(
        (await outbox.findByClientMessageId('out-2'))!.status,
        equals(OutboxMessageStatus.failed),
      );

      await outbox.markPending('out-2', updatedAt: _utc(45));
      final retriedSecond = await outbox.findByClientMessageId('out-2');
      expect(retriedSecond!.status, equals(OutboxMessageStatus.pending));
      expect(retriedSecond.errorMessage, isNull);
    });
  });

  group('DriftChatLocalStore', () {
    test(
      'should reconcile multiple steering messages folded into one turn',
      () async {
        IncomingChatMessage steer(String id, String text) =>
            IncomingChatMessage(
              conversationId: 'trip',
              clientMessageId: id,
              role: ChatMessageRole.user,
              content: text,
              createdAt: _utc(1),
            );
        await localStore.recordServerMessage(steer('one', 'Direct\n東京'));
        await localStore.recordServerMessage(steer('two', 'Noon'));
        await localStore.recordServerMessage(steer('later', 'Window seat'));

        await localStore.recordHistoryBatch([
          IncomingChatMessage(
            conversationId: 'trip',
            serverMessageId: 4,
            clientMessageId: 'one',
            mergedClientMessageIds: const ['two'],
            role: ChatMessageRole.user,
            content: 'Direct\n東京\nNoon',
            steeringParts: const ['Direct\n東京', 'Noon'],
            createdAt: _utc(1),
          ),
        ]);

        final rows = await messages.listByConversation('trip');
        expect(rows.map((m) => (m.serverMessageId, m.content)), [
          (4, 'Direct\n東京\nNoon'),
          (null, 'Window seat'),
        ]);
        expect(rows.first.steeringParts, ['Direct\n東京', 'Noon']);
        expect((await messages.listPage('trip')).single.steeringParts, [
          'Direct\n東京',
          'Noon',
        ]);
      },
    );

    test(
      'should atomically enqueue local message, reconcile incoming server '
      'message by clearing outbox, and preserve outbox on clearCache',
      () async {
        final offlineMessage = OutboxMessage(
          clientMessageId: 'client-msg-1',
          conversationId: 'conv-offline',
          text: 'Sent while offline 🚀\n```dart\nfinal x = 1;\n```',
          createdAt: _utc(10),
          updatedAt: _utc(10),
        );

        await localStore.enqueueLocalMessage(
          outboxMessage: offlineMessage,
          conversationCreatedAt: _utc(10),
        );

        final localConv = await conversations.findById('conv-offline');
        expect(localConv, isNotNull);
        expect(localConv!.latestMessageId, isNull);
        expect(
          localConv.latestMessagePreview,
          equals('Sent while offline 🚀 ```dart final x = 1; ```'),
        );
        expect(
          await outbox.findByClientMessageId('client-msg-1'),
          equals(offlineMessage),
        );

        final persisted = await localStore.recordServerMessage(
          IncomingChatMessage(
            conversationId: 'conv-offline',
            serverMessageId: 1,
            clientMessageId: 'client-msg-1',
            role: ChatMessageRole.user,
            content: offlineMessage.text,
            createdAt: _utc(15),
          ),
        );

        expect(persisted.serverMessageId, equals(1));
        expect(await outbox.findByClientMessageId('client-msg-1'), isNull);
        expect(
          (await conversations.findById('conv-offline'))!.latestMessageId,
          equals(1),
        );

        await outbox.enqueue(
          OutboxMessage(
            clientMessageId: 'client-msg-2',
            conversationId: 'conv-offline',
            text: 'Still unsent',
            createdAt: _utc(20),
            updatedAt: _utc(20),
          ),
        );

        await localStore.clearCache();

        expect(await conversations.listAll(), isEmpty);
        expect(await messages.listByConversation('conv-offline'), isEmpty);
        expect(
          (await outbox.listPending()).map((m) => m.clientMessageId),
          equals(['client-msg-2']),
        );

        await localStore.clearAll();
        expect(await outbox.listPending(), isEmpty);
      },
    );

    const photo = ChatAttachment(
      id: '0123456789abcdef0123456789abcdef',
      name: 'café.png',
      mimeType: 'image/png',
      sizeBytes: 3,
    );
    group('Assistant replies', () {
      final time = _utc(10);
      final liveSteps = [
        ActivityStep(
          stepId: 'nested',
          kind: ActivityStepKind.tool,
          status: ActivityStepStatus.completed,
          timestamp: _utc(8),
          toolName: 'lookup',
        ),
      ];
      final historySteps = [
        ActivityStep(
          stepId: 'saved',
          kind: ActivityStepKind.thought,
          status: ActivityStepStatus.completed,
          timestamp: _utc(1),
          text: 'Check the report',
        ),
      ];
      IncomingChatMessage reply({
        int? id,
        int lag = 0,
        String? clientId,
        List<ChatAttachment> attachments = const [],
        List<ActivityStep>? steps,
      }) => IncomingChatMessage(
        conversationId: 'report',
        serverMessageId: id,
        clientMessageId: clientId,
        role: ChatMessageRole.assistant,
        content: 'Done',
        createdAt: time.add(Duration(milliseconds: lag)),
        attachments: attachments,
        steps: steps,
      );

      test(
        'should update activity and files by the gateway message ID',
        () async {
          final live = await localStore.recordServerMessage(
            reply(id: 2, steps: liveSteps),
          );
          await localStore.reconcileHistoryPage(
            conversationId: 'report',
            beforeServerMessageId: null,
            hasMore: false,
            messages: [
              reply(id: 2, steps: historySteps, attachments: const [photo]),
            ],
          );

          final shown = await messages
              .watchByConversation('report', limit: 50)
              .first;

          expect(shown.messages, [
            ChatMessage(
              localId: live.localId,
              conversationId: 'report',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Done',
              createdAt: time,
              attachments: const [photo],
              steps: historySteps,
            ),
          ]);
        },
      );

      test(
        'should keep identical replies with different IDs in order',
        () async {
          await localStore.recordServerMessage(reply(id: 3, steps: liveSteps));
          await localStore.recordHistoryBatch([
            reply(id: 2, steps: historySteps),
            reply(id: 3, steps: liveSteps),
          ]);
          final rows = await messages.listByConversation('report');
          expect(rows.map((row) => row.serverMessageId), [2, 3]);
          expect(rows.map((row) => row.steps), [historySteps, liveSteps]);
        },
      );

      test(
        'should keep replies separated by a new turn in the same page',
        () async {
          final live = await localStore.recordServerMessage(
            reply(lag: 210, steps: liveSteps),
          );
          await localStore.recordHistoryBatch([
            reply(id: 2, steps: historySteps),
            IncomingChatMessage(
              conversationId: 'report',
              serverMessageId: 3,
              role: ChatMessageRole.user,
              content: 'Again',
              createdAt: time.add(const Duration(milliseconds: 100)),
            ),
          ]);

          final rows = await messages.listByConversation('report');
          expect(rows.map((row) => row.serverMessageId), [2, 3, null]);
          expect(rows.last, live);
        },
      );

      test(
        'should keep repeated real replies when a delivery is ambiguous',
        () async {
          final live = await localStore.recordServerMessage(
            reply(lag: 210, steps: liveSteps),
          );
          await localStore.recordHistoryBatch([
            reply(id: 2, steps: historySteps),
            reply(id: 3, lag: 100, steps: historySteps),
          ]);

          final rows = await messages.listByConversation('report');
          expect(rows.map((row) => row.serverMessageId), [2, 3, null]);
          expect(rows.last, live);
        },
      );

      test('should preserve both plausible live deliveries', () async {
        final first = await messages.upsert(reply(lag: 210, steps: liveSteps));
        final second = await messages.upsert(reply(lag: 310, steps: liveSteps));
        final saved = await messages.upsert(reply(id: 2, steps: historySteps));

        expect(await messages.listByConversation('report'), [
          saved,
          first,
          second,
        ]);
      });

      for (final (description, other) in [
        ('an earlier reply', reply(lag: -210, steps: liveSteps)),
        ('an ephemeral notice without activity', reply(lag: 210)),
        (
          'an unrelated file',
          reply(lag: 210, steps: liveSteps, attachments: const [photo]),
        ),
        (
          'a reply with its own client ID',
          reply(lag: 210, clientId: 'delivery', steps: liveSteps),
        ),
        ('a later reply', reply(lag: 4500, steps: liveSteps)),
      ]) {
        test('should preserve $description with identical text', () async {
          final live = await messages.upsert(other);
          final saved = await messages.upsert(
            reply(id: 2, steps: historySteps),
          );

          expect(
            await messages.listByConversation('report'),
            unorderedEquals([live, saved]),
          );
        });
      }
    });

    test('should restore file-only uploads in order after a restart and '
        'remove their bytes when history arrives', () async {
      final dir = await Directory.systemTemp.createTemp('task46_uploads_');
      addTearDown(() async {
        await dir.delete(recursive: true);
      });
      final file = File('${dir.path}/chat.sqlite');
      final upload = OutboxMessage(
        conversationId: 'thread',
        clientMessageId: 'client',
        text: '',
        createdAt: _utc(10),
        updatedAt: _utc(10),
        attachments: [
          OutgoingAttachment(
            name: photo.name,
            mimeType: photo.mimeType,
            bytes: Uint8List.fromList([0, 255, 128]),
            inlineImage: true,
          ),
          OutgoingAttachment(
            name: 'notes.txt',
            mimeType: 'text/plain',
            bytes: utf8.encode('ok'),
          ),
        ],
      );
      final first = ApolloDatabase(NativeDatabase(file));
      try {
        await DriftChatLocalStore(first).enqueueLocalMessage(
          outboxMessage: upload,
          conversationCreatedAt: _utc(10),
        );
        await DriftOutboxRepository(first)
            .markSending('client', updatedAt: _utc(11));
      } finally {
        await first.close();
      }

      final reopened = ApolloDatabase(NativeDatabase(file));
      addTearDown(reopened.close);
      final queue = DriftOutboxRepository(reopened);
      await queue.resetInFlightToPending(updatedAt: _utc(12));
      final pending = OutboxMessage(
        conversationId: 'thread',
        clientMessageId: 'client',
        text: '',
        createdAt: _utc(10),
        updatedAt: _utc(12),
        attemptCount: 1,
        attachments: upload.attachments,
      );
      expect(await queue.listPending(), [pending]);
      expect(await queue.watchByConversation('thread').first, [pending]);
      expect(
        (await DriftConversationRepository(reopened).findById('thread'))
            ?.latestMessagePreview,
        'café.png',
      );
      const files = [
        photo,
        ChatAttachment(
          id: 'abcdef0123456789abcdef0123456789',
          name: 'notes.txt',
          mimeType: 'text/plain',
          sizeBytes: 2,
        ),
      ];
      await DriftChatLocalStore(reopened).reconcileHistoryPage(
        conversationId: 'thread',
        beforeServerMessageId: null,
        hasMore: false,
        messages: [
          IncomingChatMessage(
            conversationId: 'thread',
            clientMessageId: 'client',
            serverMessageId: 7,
            role: ChatMessageRole.user,
            content: '',
            createdAt: _utc(10),
            attachments: files,
          ),
        ],
      );
      expect(await queue.watchAll().first, isEmpty);
      expect(
        await reopened.select(reopened.outboxAttachmentsTable).get(),
        isEmpty,
      );
      final page = await DriftMessageRepository(reopened).listPage('thread');
      expect(page.single.attachments, files);
    });

    test(
      'should replace the assistant text and attachments by server ID',
      () async {
        final original = await localStore.recordServerMessage(
          IncomingChatMessage(
            conversationId: 'thread',
            serverMessageId: 7,
            role: ChatMessageRole.assistant,
            content: 'draft',
            createdAt: _utc(20),
          ),
        );
        await localStore.recordServerMessage(
          IncomingChatMessage(
            conversationId: 'thread',
            serverMessageId: 7,
            role: ChatMessageRole.assistant,
            content: 'done',
            createdAt: _utc(21),
            attachments: const [photo],
          ),
        );
        final shown = await messages
            .watchByConversation('thread', limit: 50)
            .first;
        expect(shown.messages, [
          ChatMessage(
            localId: original.localId,
            conversationId: 'thread',
            serverMessageId: 7,
            role: ChatMessageRole.assistant,
            content: 'done',
            createdAt: _utc(21),
            attachments: const [photo],
          ),
        ]);
      },
    );

    test('should persist large Unicode conversations, messages, and outbox '
        'across database file reopen', () async {
      final tempDir = await Directory.systemTemp.createTemp('apollo_drift_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });
      final dbFile = File('${tempDir.path}/apollo.sqlite');

      final largeBody = '🚀 日本語 & "quoted"\n' * 3500;
      expect(utf8.encode(largeBody).length, greaterThan(80000));

      final firstDb = ApolloDatabase(NativeDatabase(dbFile));
      try {
        final store = DriftChatLocalStore(firstDb);
        await store.recordServerMessage(
          IncomingChatMessage(
            conversationId: 'conv-disk',
            serverMessageId: 1,
            clientMessageId: 'disk-msg-1',
            role: ChatMessageRole.user,
            content: largeBody,
            createdAt: _utc(100),
          ),
        );
        await DriftOutboxRepository(firstDb).enqueue(
          OutboxMessage(
            clientMessageId: 'disk-out-1',
            conversationId: 'conv-disk',
            text: 'Durable unsent message café',
            createdAt: _utc(105),
            updatedAt: _utc(105),
          ),
        );
      } finally {
        await firstDb.close();
      }

      final reopenedDb = ApolloDatabase(NativeDatabase(dbFile));
      try {
        final storedMessages = await DriftMessageRepository(reopenedDb)
            .listByConversation('conv-disk');
        expect(storedMessages.single.content, equals(largeBody));
        final storedOutbox = await DriftOutboxRepository(reopenedDb)
            .listPending();
        expect(storedOutbox.single.text, equals('Durable unsent message café'));
      } finally {
        await reopenedDb.close();
      }
    });

    test('should reconcile synced conversations while preserving local '
        'previews, read watermarks, and offline outbox threads', () async {
      await localStore.recordServerMessage(
        IncomingChatMessage(
          conversationId: 'conv-keep',
          serverMessageId: 5,
          role: ChatMessageRole.assistant,
          content: 'Cached preview text',
          createdAt: _utc(100),
        ),
      );
      await conversations.markRead('conv-keep', lastReadMessageId: 5);

      await localStore.recordServerMessage(
        IncomingChatMessage(
          conversationId: 'conv-remote-deleted',
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'Deleted remotely',
          createdAt: _utc(90),
        ),
      );

      await localStore.enqueueLocalMessage(
        outboxMessage: OutboxMessage(
          clientMessageId: 'out-local-only',
          conversationId: 'conv-local-outbox',
          text: 'Queued offline thread',
          createdAt: _utc(150),
          updatedAt: _utc(150),
        ),
        conversationCreatedAt: _utc(150),
      );

      final result = await localStore.reconcileSyncedConversations([
        ChatConversationSummary(
          conversationId: 'conv-keep',
          title: 'Updated title',
          titleSource: ChatConversationTitleSource.llm,
          latestMessageId: 6,
          createdAt: _utc(100),
          updatedAt: _utc(200),
        ),
        ChatConversationSummary(
          conversationId: 'conv-new-remote',
          title: 'Started on another phone',
          titleSource: ChatConversationTitleSource.user,
          latestMessageId: 2,
          createdAt: _utc(210),
          updatedAt: _utc(220),
        ),
      ]);

      expect(result.deletedIds, equals({'conv-remote-deleted'}));
      expect(result.history, [
        (conversationId: 'conv-keep', cachedId: 5, serverId: 6),
      ]);
      expect(await conversations.findById('conv-remote-deleted'), isNull);
      expect(await messages.listByConversation('conv-remote-deleted'), isEmpty);

      final kept = await conversations.findById('conv-keep');
      expect(kept!.title, equals('Updated title'));
      expect(kept.latestMessageId, equals(6));
      expect(kept.lastReadMessageId, equals(5));
      expect(kept.latestMessagePreview, equals('Cached preview text'));

      final remoteOnly = await conversations.findById('conv-new-remote');
      expect(remoteOnly!.title, equals('Started on another phone'));

      final offlineOutbox = await conversations.findById('conv-local-outbox');
      expect(offlineOutbox, isNotNull);
      expect(await outbox.findByClientMessageId('out-local-only'), isNotNull);
    });

    test(
      'should remember live read confirmations for omitted threads',
      () async {
        await localStore.reconcileSyncedConversations([
          ChatConversationSummary(
            conversationId: 'trip',
            latestMessageId: 8,
            lastReadMessageId: 2,
            createdAt: _utc(1),
            updatedAt: _utc(8),
          ),
        ], nextCursor: 'one');
        await conversations.markRead('trip', lastReadMessageId: 5);
        await localStore.reconcileSyncedConversations(
          const [],
          deletedConversationIds: const {},
          readsDuringSync: const {'trip': 6},
          nextCursor: 'two',
        );

        final result = await localStore.reconcileSyncedConversations(
          const [],
          deletedConversationIds: const {},
          nextCursor: 'three',
        );

        expect(result.pendingReads, isEmpty);
        expect(result.readPositions, {'trip': 6});
        expect((await conversations.findById('trip'))!.lastReadMessageId, 6);
      },
    );

    test(
      'should only delete explicit, unprotected threads from a delta',
      () async {
        ChatConversationSummary summary(String id) => ChatConversationSummary(
          conversationId: id,
          title: 'Thread $id',
          createdAt: _utc(10),
          updatedAt: _utc(20),
        );
        await localStore.reconcileSyncedConversations([
          summary('omitted'),
          summary('deleted'),
          summary('active'),
          summary('emoji'),
        ], nextCursor: 'one');
        final queued = OutboxMessage(
          clientMessageId: 'pending',
          conversationId: 'offline',
          text: 'Not sent',
          createdAt: _utc(30),
          updatedAt: _utc(30),
        );
        await localStore.enqueueLocalMessage(
          outboxMessage: queued,
          conversationCreatedAt: _utc(30),
        );

        final result = await localStore.reconcileSyncedConversations(
          [summary('new')],
          deletedConversationIds: const {
            'deleted',
            'active',
            'emoji',
            'offline',
          },
          updatedDuringSync: const {'active'},
          emojiUpdatesDuringSync: const {'emoji'},
          nextCursor: 'two',
        );

        expect(result.deletedIds, {'deleted'});
        expect((await conversations.listAll()).map((c) => c.id), [
          'offline',
          'active',
          'emoji',
          'new',
          'omitted',
        ]);
        expect(await outbox.listPending(), [queued]);
      },
    );

    test(
      'should refresh and clear previews without marking messages read',
      () async {
        ChatConversationSummary summary(int? id, String? preview) =>
            ChatConversationSummary(
              conversationId: 'dinner',
              latestMessageId: id,
              latestMessagePreview: preview,
              createdAt: _utc(100),
              updatedAt: _utc(150),
            );

        await localStore.reconcileSyncedConversations([summary(1, 'Six?')]);
        await conversations.markRead('dinner', lastReadMessageId: 1);
        await localStore.reconcileSyncedConversations([summary(2, 'Seven?')]);

        final updated = await conversations.findById('dinner');
        expect(updated!.latestMessagePreview, 'Seven?');
        expect(updated.lastReadMessageId, 1);

        await localStore.reconcileSyncedConversations([summary(null, null)]);
        expect(
          (await conversations.findById('dinner'))!.latestMessagePreview,
          isNull,
        );
      },
    );

    test('should keep an offline reply in the preview during sync', () async {
      await localStore.enqueueLocalMessage(
        outboxMessage: OutboxMessage(
          clientMessageId: 'reply',
          conversationId: 'dinner',
          text: 'Seven works for me.',
          createdAt: _utc(150),
          updatedAt: _utc(150),
        ),
        conversationCreatedAt: _utc(100),
      );

      await localStore.reconcileSyncedConversations([
        ChatConversationSummary(
          conversationId: 'dinner',
          latestMessageId: 4,
          latestMessagePreview: 'Does seven work?',
          createdAt: _utc(100),
          updatedAt: _utc(120),
        ),
      ]);

      final dinner = await conversations.findById('dinner');
      expect(dinner!.latestMessagePreview, 'Seven works for me.');
    });

    test(
      'should apply an emoji without changing activity or read state',
      () async {
        final initial = Conversation(
          id: 'dinner',
          title: 'Friday',
          latestMessageId: 7,
          lastReadMessageId: 5,
          latestMessagePreview: 'Seven works.',
          createdAt: _utc(10),
          updatedAt: _utc(20),
        );
        await conversations.upsert(initial);

        await localStore.applyConversationEvent(
          ChatConversationEvent(
            conversationId: 'dinner',
            action: ChatConversationAction.updated,
            timestamp: _utc(100),
            emoji: '👩🏽‍🍳',
          ),
        );

        final updated = await conversations.findById('dinner');
        expect(updated, initial.copyWith(emoji: '👩🏽‍🍳'));
        expect(updated, isNot(initial));
      },
    );

    test('should keep the emoji on a later sync without one', () async {
      await localStore.reconcileSyncedConversations([
        ChatConversationSummary(
          conversationId: 'trip',
          emoji: '🇵🇹',
          createdAt: _utc(10),
          updatedAt: _utc(20),
        ),
      ]);

      await localStore.reconcileSyncedConversations([
        ChatConversationSummary(
          conversationId: 'trip',
          title: 'Lisbon',
          createdAt: _utc(10),
          updatedAt: _utc(30),
        ),
      ]);

      expect(
        await conversations.findById('trip'),
        Conversation(
          id: 'trip',
          title: 'Lisbon',
          emoji: '🇵🇹',
          createdAt: _utc(10),
          updatedAt: _utc(30),
        ),
      );
    });

    test('should apply live conversation events and cascade delete messages '
        'and outbox entries', () async {
      await localStore.applyConversationEvent(
        ChatConversationEvent(
          conversationId: 'conv-live',
          action: ChatConversationAction.created,
          title: 'Initial title',
          emoji: '🎨',
          titleSource: ChatConversationTitleSource.derived,
          latestMessageId: 1,
          createdAt: _utc(100),
          updatedAt: _utc(100),
          timestamp: _utc(100),
        ),
      );
      await localStore.enqueueLocalMessage(
        outboxMessage: OutboxMessage(
          clientMessageId: 'out-live-1',
          conversationId: 'conv-live',
          text: 'Pending follow-up',
          createdAt: _utc(110),
          updatedAt: _utc(110),
        ),
        conversationCreatedAt: _utc(100),
      );

      await localStore.applyConversationEvent(
        ChatConversationEvent(
          conversationId: 'conv-live',
          action: ChatConversationAction.updated,
          title: 'Polished title ✨',
          titleSource: ChatConversationTitleSource.llm,
          updatedAt: _utc(120),
          timestamp: _utc(120),
        ),
      );

      final updated = await conversations.findById('conv-live');
      expect(updated!.title, equals('Polished title ✨'));
      expect(updated.emoji, '🎨');
      expect(updated.latestMessagePreview, equals('Pending follow-up'));

      await localStore.applyConversationEvent(
        ChatConversationEvent(
          conversationId: 'conv-live',
          action: ChatConversationAction.deleted,
          timestamp: _utc(130),
        ),
      );

      expect(await conversations.findById('conv-live'), isNull);
      expect(await outbox.findByClientMessageId('out-live-1'), isNull);
    });

    test(
      'should record history batches atomically, clear matching outbox '
      'items, and reconcile pages in place without touching older pages',
      () async {
        await localStore.enqueueLocalMessage(
          outboxMessage: OutboxMessage(
            clientMessageId: 'out-delta-3',
            conversationId: 'conv-hist',
            text: 'User turn 3',
            createdAt: _utc(30),
            updatedAt: _utc(30),
          ),
          conversationCreatedAt: _utc(10),
        );

        await localStore.recordHistoryBatch([
          for (var id = 1; id <= 6; id++)
            IncomingChatMessage(
              conversationId: 'conv-hist',
              serverMessageId: id,
              clientMessageId: id == 3 ? 'out-delta-3' : null,
              role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
              content: 'Message #$id',
              createdAt: _utc(id * 10),
            ),
        ]);

        expect(await outbox.findByClientMessageId('out-delta-3'), isNull);
        final initialMessages = await messages.listByConversation('conv-hist');
        expect(
          initialMessages.map((m) => m.serverMessageId),
          equals([1, 2, 3, 4, 5, 6]),
        );
        final localIdOfMsg4 = initialMessages
            .firstWhere((m) => m.serverMessageId == 4)
            .localId;

        await localStore.reconcileHistoryPage(
          conversationId: 'conv-hist',
          beforeServerMessageId: null,
          hasMore: true,
          messages: [
            IncomingChatMessage(
              conversationId: 'conv-hist',
              serverMessageId: 4,
              role: ChatMessageRole.assistant,
              content: 'Message #4 (edited)',
              createdAt: _utc(40),
            ),
            IncomingChatMessage(
              conversationId: 'conv-hist',
              serverMessageId: 6,
              role: ChatMessageRole.assistant,
              content: 'Message #6',
              createdAt: _utc(60),
            ),
          ],
        );

        final afterNewestReconcile = await messages.listByConversation(
          'conv-hist',
        );
        expect(
          afterNewestReconcile.map((m) => m.serverMessageId),
          equals([1, 2, 3, 4, 6]),
        );
        final updatedMsg4 = afterNewestReconcile.firstWhere(
          (m) => m.serverMessageId == 4,
        );
        expect(updatedMsg4.localId, equals(localIdOfMsg4));
        expect(updatedMsg4.content, equals('Message #4 (edited)'));

        await localStore.reconcileHistoryPage(
          conversationId: 'conv-hist',
          beforeServerMessageId: 4,
          hasMore: false,
          messages: [
            IncomingChatMessage(
              conversationId: 'conv-hist',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Message #2 (compacted)',
              createdAt: _utc(20),
            ),
          ],
        );

        final afterOlderReconcile = await messages.listByConversation(
          'conv-hist',
        );
        expect(
          afterOlderReconcile.map((m) => m.serverMessageId),
          equals([2, 4, 6]),
        );
        expect(
          afterOlderReconcile.first.content,
          equals('Message #2 (compacted)'),
        );

        await localStore.reconcileHistoryPage(
          conversationId: 'conv-hist',
          beforeServerMessageId: null,
          hasMore: false,
          messages: [
            IncomingChatMessage(
              conversationId: 'conv-hist',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Rewound tail',
              createdAt: _utc(20),
            ),
          ],
        );

        final afterRewind = await messages.listByConversation('conv-hist');
        expect(afterRewind.map((m) => m.serverMessageId), equals([2]));
        final conv = await conversations.findById('conv-hist');
        expect(conv!.latestMessageId, equals(2));
        expect(conv.latestMessagePreview, equals('Rewound tail'));
      },
    );
  });

  group('ApolloDatabase', () {
    test('should enable WAL journal mode on file-backed databases', () async {
      final tempDir = await Directory.systemTemp.createTemp('apollo_wal_test_');
      final file = File('${tempDir.path}/apollo.sqlite');
      final fileDb = ApolloDatabase(NativeDatabase(file));
      addTearDown(() async {
        await fileDb.close();
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final row = await fileDb.customSelect('PRAGMA journal_mode').getSingle();
      expect(row.read<String>('journal_mode').toLowerCase(), 'wal');
    });
  });

  group('DriftConversationRepository watch deduplication', () {
    test('should not re-emit unchanged conversation list when identical '
        'metadata is written', () async {
      await conversations.upsert(
        Conversation(
          id: 'conv-1',
          title: 'One',
          createdAt: _utc(1),
          updatedAt: _utc(1),
        ),
      );

      final emissions = <List<Conversation>>[];
      final sub = conversations.watchAll().listen(emissions.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(emissions, hasLength(1));

      await conversations.upsert(
        Conversation(
          id: 'conv-1',
          title: 'One',
          createdAt: _utc(1),
          updatedAt: _utc(1),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(emissions, hasLength(1));
    });
  });
}
