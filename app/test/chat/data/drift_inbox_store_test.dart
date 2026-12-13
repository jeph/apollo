import 'dart:io';

import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_conversation_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

InboxCard _card(
  int id, {
  String? title,
  DateTime? createdAt,
  String content = 'Rendez-vous à 東京\n**Today**',
  bool isRead = false,
  String? conversationId,
}) => InboxCard(
  cardId: id,
  title: title,
  content: content,
  createdAt: createdAt ?? DateTime.utc(2026, 12, 7, 12, 30, 15, 123),
  isRead: isRead,
  conversationId: conversationId,
);

OutboxMessage _reply(int cardId, String thread) => OutboxMessage(
  clientMessageId: 'reply-$thread',
  conversationId: thread,
  inboxCardId: cardId,
  text: 'Tell me more',
  createdAt: DateTime.utc(2026, 12, 7, 13),
  updatedAt: DateTime.utc(2026, 12, 7, 13),
);

void main() {
  group('OutboxMessage', () {
    test('should reject non-positive inbox card IDs', () {
      expect(() => _reply(0, 'zero'), throwsArgumentError);
      expect(() => _reply(-1, 'negative'), throwsArgumentError);
    });
  });

  group('DriftChatLocalStore inbox', () {
    late ApolloDatabase db;
    late DriftChatLocalStore store;
    late DriftOutboxRepository outbox;

    setUp(() {
      db = ApolloDatabase(NativeDatabase.memory());
      store = DriftChatLocalStore(db);
      outbox = DriftOutboxRepository(db);
    });

    tearDown(() => db.close());

    Future<void> enqueue(OutboxMessage reply) => store.enqueueLocalMessage(
      outboxMessage: reply,
      conversationCreatedAt: reply.createdAt,
    );

    test(
      'should merge updates by card ID and keep other pages in order',
      () async {
        final first = _card(2, title: 'Earlier');
        final last = _card(12, isRead: true, conversationId: 'other-device');
        await store.upsertInboxCards([last, _card(4, title: 'Original')]);
        final updated = _card(4, content: 'Revised', isRead: true);

        await store.upsertInboxCards([updated, first]);

        expect(await store.watchInbox().first, [first, updated, last]);
      },
    );

    test('should order late arrivals by time and break ties by ID', () async {
      final midnight = _card(3, createdAt: DateTime(2026, 12, 7, 0, 18));
      final early = _card(1, createdAt: DateTime(2026, 12, 7, 2, 5));
      final digest = _card(2, createdAt: DateTime(2026, 12, 7, 8, 30));
      final reminder = _card(4, createdAt: digest.createdAt);
      await store.upsertInboxCards([reminder, early, digest]);

      await store.upsertInboxCards([midnight]);

      expect(await store.watchInbox().first, [
        midnight,
        early,
        digest,
        reminder,
      ]);
    });

    test('should keep newer offline reads pending across stale sync and '
        'an older acknowledgement', () async {
      await store.upsertInboxCards([_card(4), _card(7), _card(8)]);
      await store.markInboxRead(4);
      await store.markInboxRead(7);
      await store.markInboxRead(4);
      await store.confirmInboxRead(4);
      await store.upsertInboxCards([_card(7), _card(2)]);

      expect(await store.pendingInboxRead(), 7);
      expect(await store.watchInbox().first, [
        _card(2, isRead: true),
        _card(4, isRead: true),
        _card(7, isRead: true),
        _card(8),
      ]);
    });

    test('should stop retrying a confirmed read without undoing it', () async {
      await store.upsertInboxCards([_card(3)]);
      await store.markInboxRead(3);

      await store.confirmInboxRead(3);

      expect(await store.pendingInboxRead(), isNull);
      expect(await store.watchInbox().first, [_card(3, isRead: true)]);
    });

    test(
      'should reject another reply without creating a second thread',
      () async {
        final first = _reply(5, 'first');
        await store.upsertInboxCards([_card(5)]);
        await enqueue(first);

        await expectLater(
          enqueue(_reply(5, 'second')),
          throwsA(isA<InboxReplyUnavailableException>()),
        );

        expect(await store.watchInbox().first, [
          _card(5, conversationId: 'first'),
        ]);
        expect(await outbox.listPending(), [first]);
        final threads = await DriftConversationRepository(db).listAll();
        expect(threads.map((thread) => thread.id), ['first']);
      },
    );

    test('should reject replies to cards missing from the cache', () async {
      await expectLater(
        enqueue(_reply(11, 'missing')),
        throwsA(isA<InboxReplyUnavailableException>()),
      );

      expect(await outbox.listPending(), isEmpty);
      expect(await DriftConversationRepository(db).listAll(), isEmpty);
    });

    test('should prefer a server link to a pending offline reply', () async {
      await store.upsertInboxCards([_card(9)]);
      await enqueue(_reply(9, 'local'));
      final linked = _card(9, conversationId: 'remote');

      await store.upsertInboxCards([linked]);

      expect(await store.watchInbox().first, [linked]);
    });

    test(
      'should retain an acknowledged thread until the server unlinks it',
      () async {
        final reply = _reply(6, 'local');
        await store.upsertInboxCards([_card(6)]);
        await enqueue(reply);
        await store.recordServerMessage(
          IncomingChatMessage(
            conversationId: reply.conversationId,
            clientMessageId: reply.clientMessageId,
            serverMessageId: 33,
            role: ChatMessageRole.user,
            content: reply.text,
            createdAt: reply.createdAt,
          ),
        );
        expect(await outbox.listPending(), isEmpty);
        expect(await store.watchInbox().first, [
          _card(6, conversationId: 'local'),
        ]);

        await store.upsertInboxCards([_card(6)]);

        expect(await store.watchInbox().first, [_card(6)]);
      },
    );

    test(
      'should make the card available again when its thread is deleted',
      () async {
        await store.upsertInboxCards([_card(5)]);
        await enqueue(_reply(5, 'removed'));

        await store.deleteConversation('removed');
        final next = _reply(5, 'replacement');
        await enqueue(next);

        expect(await outbox.listPending(), [next]);
        expect(await store.watchInbox().first, [
          _card(5, conversationId: 'replacement'),
        ]);
      },
    );

    test('should restore unsent replies and reads after clearing the cache '
        'and discard both on clearAll', () async {
      final reply = _reply(9, 'offline');
      await store.upsertInboxCards([_card(9)]);
      await store.markInboxRead(9);
      await enqueue(reply);

      await store.clearCache();

      expect(await store.watchInbox().first, isEmpty);
      expect(await outbox.listPending(), [reply]);
      expect(await store.pendingInboxRead(), 9);
      await store.upsertInboxCards([_card(9)]);
      expect(await store.watchInbox().first, [
        _card(9, isRead: true, conversationId: 'offline'),
      ]);

      await store.clearAll();

      expect(await store.watchInbox().first, isEmpty);
      expect(await outbox.listPending(), isEmpty);
      expect(await store.pendingInboxRead(), isNull);
    });
  });

  group('Inbox persistence', () {
    test(
      'should reopen with the offline read and reply still queued',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'apollo_inbox_',
        );
        addTearDown(() async {
          await directory.delete(recursive: true);
        });
        final file = File('${directory.path}/apollo.sqlite');
        final reply = _reply(13, 'queued');
        final db = ApolloDatabase(NativeDatabase(file));
        try {
          final store = DriftChatLocalStore(db);
          await store.upsertInboxCards([_card(13)]);
          await store.markInboxRead(13);
          await store.enqueueLocalMessage(
            outboxMessage: reply,
            conversationCreatedAt: reply.createdAt,
          );
        } finally {
          await db.close();
        }

        final reopened = ApolloDatabase(NativeDatabase(file));
        addTearDown(reopened.close);
        final store = DriftChatLocalStore(reopened);

        expect(await store.pendingInboxRead(), 13);
        expect(await store.watchInbox().first, [
          _card(13, isRead: true, conversationId: 'queued'),
        ]);
        expect(await DriftOutboxRepository(reopened).listPending(), [reply]);
      },
    );
  });
}
