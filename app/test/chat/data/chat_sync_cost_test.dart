import 'dart:async';

import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_conversation_repository.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Reads extends QueryInterceptor {
  int queries = 0;
  int rows = 0;

  void reset() {
    queries = 0;
    rows = 0;
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final result = await executor.runSelect(statement, args);
    queries++;
    rows += result.length;
    return result;
  }
}

void main() {
  final time = DateTime.utc(2026, 12, 10);
  late ApolloDatabase db;
  late _Reads reads;
  late DriftChatLocalStore store;
  late DriftMessageRepository messages;

  setUp(() {
    reads = _Reads();
    db = ApolloDatabase(NativeDatabase.memory().interceptWith(reads));
    store = DriftChatLocalStore(db);
    messages = DriftMessageRepository(db);
  });
  tearDown(() => db.close());

  Future<int> writes() async =>
      (await db.customSelect('SELECT total_changes() AS writes').getSingle())
          .read<int>('writes');

  IncomingChatMessage message(
    String thread,
    int? id, {
    String? text,
    int steps = 0,
  }) => IncomingChatMessage(
    conversationId: thread,
    serverMessageId: id,
    role: ChatMessageRole.assistant,
    content: text ?? 'Reply $id',
    createdAt: time.add(Duration(seconds: id ?? 2)),
    steps: [
      for (var i = 0; i < steps; i++)
        ActivityStep(
          stepId: 's$i',
          kind: ActivityStepKind.thought,
          status: ActivityStepStatus.completed,
          timestamp: time,
          text: 'résumé $i',
        ),
    ],
  );

  group('Conversation sync', () {
    test('should retry a delta without loading unrelated summaries or '
        'rewriting its checkpoint', () async {
      await messages.upsertAll([
        for (var i = 0; i < 100; i++) message('c$i', 1),
      ]);
      await store.reconcileSyncedConversations(
        [
          ChatConversationSummary(
            conversationId: 'c3',
            latestMessageId: 2,
            createdAt: time,
            updatedAt: time.add(const Duration(seconds: 2)),
          ),
        ],
        deletedConversationIds: const {},
        nextCursor: 'two',
      );
      final before = await writes();
      reads.reset();

      final retry = await store.reconcileSyncedConversations(
        const [],
        deletedConversationIds: const {},
        nextCursor: 'two',
      );

      expect(retry.history, [(conversationId: 'c3', cachedId: 1, serverId: 2)]);
      expect((reads.queries, reads.rows), (1, 1));
      expect(await writes(), before);
    });

    test(
      'should read cached IDs together and write only changed summaries',
      () async {
        final conversations = DriftConversationRepository(db);
        ChatConversationSummary summary(
          int index, {
          String? title,
          int latest = 1,
        }) => ChatConversationSummary(
          conversationId: 'c$index',
          createdAt: time,
          updatedAt: time.add(const Duration(seconds: 1)),
          latestMessageId: latest,
          title: title,
        );
        final summaries = List.generate(100, summary);
        await messages.upsertAll([
          for (var i = 0; i < 100; i++) message('c$i', 1),
        ]);
        await store.reconcileSyncedConversations(summaries);
        await conversations.markRead('c1', lastReadMessageId: 1);
        final before = await writes();
        reads.reset();

        final same = await store.reconcileSyncedConversations(summaries);

        expect(same.history, isEmpty);
        expect((reads.queries, reads.rows), (1, 100));
        expect(await writes(), before);
        summaries[1] = summary(1, title: 'Revised', latest: 2);
        reads.reset();
        final changed = await store.reconcileSyncedConversations(summaries);
        expect((reads.queries, reads.rows), (1, 100));
        expect(await writes(), before + 1);
        expect(changed.history, [
          (conversationId: 'c1', cachedId: 1, serverId: 2),
        ]);
        expect((await conversations.findById('c1'))!.lastReadMessageId, 1);
        final retry = await store.reconcileSyncedConversations(summaries);
        expect(retry.history, changed.history);
        expect(await writes(), before + 1);
      },
    );
  });

  group('Active history', () {
    test(
      'should check a whole cached page for duplicates without rewriting it',
      () async {
        await messages.upsertAll([
          for (var i = 1; i <= 50; i++) message('thread', i, steps: 1),
          message('thread', null, text: 'Transient notice'),
        ]);
        final before = await writes();
        reads.reset();

        final page = await messages.listPage('thread');

        expect(page.map((m) => m.serverMessageId), [
          for (var i = 1; i <= 50; i++) i,
        ]);
        expect(reads.queries, lessThanOrEqualTo(3));
        expect(reads.rows, 100);
        expect(await writes(), before);
      },
    );

    test('should read only new bodies and steps on a mixed append', () async {
      await messages.upsertAll([
        for (var i = 1; i <= 250; i++) message('thread', i, steps: 4),
        message('thread', null, text: 'live'),
      ]);
      final snapshots = StreamIterator(messages.watchByConversation('thread'));
      addTearDown(snapshots.cancel);
      reads.reset();
      expect(await snapshots.moveNext(), isTrue);
      expect(reads.rows, 1252);
      expect(snapshots.current[2].content, 'live');
      expect(snapshots.current.last.steps.map((step) => step.stepId), [
        's0',
        's1',
        's2',
        's3',
      ]);
      reads.reset();

      await messages.upsert(message('elsewhere', 1, steps: 12));
      await messages.upsert(message('thread', 251, steps: 2));
      expect(await snapshots.moveNext(), isTrue);

      expect(reads.rows, lessThanOrEqualTo(8));
      expect(snapshots.current.last.serverMessageId, 251);
      expect(snapshots.current.last.steps.map((step) => step.stepId), [
        's0',
        's1',
      ]);
      expect(snapshots.current, await messages.listByConversation('thread'));
      final oldest = await messages.listPage(
        'thread',
        beforeServerMessageId: 3,
      );
      expect(oldest.map((item) => item.serverMessageId), [1, 2]);
    });

    test('should merge backfills, live replies, edits and rewinds', () async {
      await messages.upsert(message('thread', 3, steps: 1));
      final snapshots = StreamIterator(messages.watchByConversation('thread'));
      addTearDown(snapshots.cancel);
      expect(await snapshots.moveNext(), isTrue);
      await messages.upsertAll([
        message('thread', 1),
        message('thread', null, text: 'live'),
        message('thread', 4),
      ]);
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current.map((m) => m.content), [
        'Reply 1',
        'live',
        'Reply 3',
        'Reply 4',
      ]);
      await messages.upsert(message('thread', 3, text: 'edited'));
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current[2].steps, isEmpty);
      expect(snapshots.current[2].content, 'edited');
      await messages.deleteAfterServerMessageId('thread', serverMessageId: 1);
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current.map((m) => m.content), ['Reply 1', 'live']);
      await store.deleteConversation('thread');
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current, isEmpty);
    });
  });
}
