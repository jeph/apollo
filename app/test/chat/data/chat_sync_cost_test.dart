import 'dart:async';
import 'dart:io';

import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_conversation_repository.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/domain/chat_history_fingerprint.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

final class _Reads extends QueryInterceptor {
  int queries = 0;
  int rows = 0;
  int characters = 0;

  void reset() {
    queries = 0;
    rows = 0;
    characters = 0;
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
    for (final row in result) {
      characters += row.values.whereType<String>().join().length;
    }
    return result;
  }
}

final class _CountingDigest implements Sha256Digest {
  static int hashes = 0;

  @override
  Future<Uint8List> hash(Uint8List bytes) async {
    hashes++;
    return Uint8List.fromList(sha256.convert(bytes).bytes);
  }
}

void main() {
  final time = DateTime.utc(2026, 12, 10);
  late ApolloDatabase db;
  late _Reads reads;
  late DriftChatLocalStore store;
  late DriftMessageRepository messages;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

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

  Future<void> rewind(String thread, {required int lastId}) =>
      store.reconcileHistoryPage(
        conversationId: thread,
        beforeServerMessageId: null,
        messages: [for (var i = 1; i <= lastId; i++) message(thread, i)],
        hasMore: false,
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
      final snapshots = StreamIterator(
        messages.watchByConversation('thread', limit: 300),
      );
      addTearDown(snapshots.cancel);
      reads.reset();
      expect(await snapshots.moveNext(), isTrue);
      expect(reads.rows, 502);
      expect(snapshots.current.hasOlder, isFalse);
      expect(snapshots.current.messages[2].content, 'live');
      expect(snapshots.current.messages.last.stepCount, 4);
      reads.reset();

      await messages.upsert(message('elsewhere', 1, steps: 12));
      await messages.upsert(message('thread', 251, steps: 2));
      expect(await snapshots.moveNext(), isTrue);

      expect(reads.rows, lessThanOrEqualTo(8));
      expect(snapshots.current.messages.last.serverMessageId, 251);
      expect(snapshots.current.messages.last.stepCount, 2);
      expect(
        snapshots.current.messages,
        await messages.listByConversation('thread'),
      );
      final oldest = await messages.listPage(
        'thread',
        beforeServerMessageId: 3,
      );
      expect(oldest.map((item) => item.serverMessageId), [1, 2]);
    });

    test('should merge backfills, live replies, edits and rewinds', () async {
      await messages.upsert(message('thread', 3, steps: 1));
      final snapshots = StreamIterator(
        messages.watchByConversation('thread', limit: 50),
      );
      addTearDown(snapshots.cancel);
      expect(await snapshots.moveNext(), isTrue);
      await messages.upsertAll([
        message('thread', 1),
        message('thread', null, text: 'live'),
        message('thread', 4),
      ]);
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current.messages.map((m) => m.content), [
        'Reply 1',
        'live',
        'Reply 3',
        'Reply 4',
      ]);
      await messages.upsert(message('thread', 3, text: 'edited'));
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current.messages[2].steps, isEmpty);
      expect(snapshots.current.messages[2].content, 'edited');
      await rewind('thread', lastId: 1);
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current.messages.map((m) => m.content), [
        'Reply 1',
        'live',
      ]);
      await store.deleteConversation('thread');
      expect(await snapshots.moveNext(), isTrue);
      expect(snapshots.current, const MessageWindow());
    });

    test(
      'should open a long thread by reading only its newest messages',
      () async {
        await messages.upsertAll([
          for (var i = 1; i <= 250; i++) message('thread', i, steps: 4),
        ]);
        reads.reset();

        final shown = await messages
            .watchByConversation('thread', limit: 50)
            .first;

        expect(shown.hasOlder, isTrue);
        expect(shown.messages.map((m) => m.serverMessageId), [
          for (var i = 201; i <= 250; i++) i,
        ]);
        expect(shown.messages.first.stepCount, 4);
        expect(reads.rows, 103);
      },
    );

    group('with 2 MB of steps', () {
      final steps = [
        for (var i = 0; i < 32; i++)
          ActivityStep(
            stepId: 'tool-$i',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.completed,
            timestamp: time,
            toolName: 'read_file',
            arguments: '{"path":"réservations_$i.md"}',
            result: '東京 🗼 $i ${'x' * 64000}',
          ),
      ];
      final answer = IncomingChatMessage(
        conversationId: 'thread',
        serverMessageId: 1,
        role: ChatMessageRole.assistant,
        content: 'Booked',
        createdAt: time,
        steps: steps,
      );

      test('should open a chat without reading them and load them '
          'whole', () async {
        await messages.upsert(answer);
        reads.reset();

        final shown =
            (await messages.watchByConversation('thread', limit: 50).first)
                .messages
                .single;

        expect(shown.stepCount, 32);
        expect(reads.characters, lessThan(100));
        expect(await messages.listSteps(shown.localId!), steps);
      });

      test('should fingerprint a saved page away from the isolate that '
          'asks', () async {
        final folder = await Directory.systemTemp.createTemp('fingerprint');
        addTearDown(() => folder.delete(recursive: true));
        final saved = ApolloDatabase(
          NativeDatabase.createInBackground(File('${folder.path}/chat.sqlite')),
        );
        addTearDown(saved.close);
        final digest = _CountingDigest();
        final repository = DriftMessageRepository(saved, sha256: digest);
        await repository.upsertAll([answer, message('thread', 2)]);
        final expected = await computeHistoryPageFingerprint([
          answer.toMessage(),
          message('thread', 2).toMessage(),
        ], sha256: digest);
        _CountingDigest.hashes = 0;

        expect(await repository.describePage('thread', limit: 50), (
          oldestServerMessageId: 1,
          fingerprint: expected,
        ));
        expect(await repository.describePage('elsewhere', limit: 50), isNull);
        expect(_CountingDigest.hashes, 0);
      });
    });

    test('should show a thread that fits the limit as complete', () async {
      await messages.upsertAll([
        for (var i = 1; i <= 50; i++) message('thread', i),
      ]);

      final shown = await messages
          .watchByConversation('thread', limit: 50)
          .first;

      expect(shown.hasOlder, isFalse);
      expect(shown.messages.map((m) => m.serverMessageId), [
        for (var i = 1; i <= 50; i++) i,
      ]);
    });

    test('should show older messages once the limit grows', () async {
      await messages.upsertAll([
        for (var i = 1; i <= 7; i++) message('thread', i),
      ]);

      final newest = await messages
          .watchByConversation('thread', limit: 3)
          .first;
      final grown = await messages
          .watchByConversation('thread', limit: 6)
          .first;
      final whole = await messages
          .watchByConversation('thread', limit: 9)
          .first;

      expect(newest.messages.map((m) => m.serverMessageId), [5, 6, 7]);
      expect(newest.hasOlder, isTrue);
      expect(grown.messages.map((m) => m.serverMessageId), [2, 3, 4, 5, 6, 7]);
      expect(grown.hasOlder, isTrue);
      expect(whole.messages.map((m) => m.serverMessageId), [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
      ]);
      expect(whole.hasOlder, isFalse);
    });

    test('should add new replies but keep older backfills out of a partial '
        'window', () async {
      await messages.upsertAll([
        for (var i = 11; i <= 15; i++) message('thread', i),
      ]);
      final snapshots = StreamIterator(
        messages.watchByConversation('thread', limit: 3),
      );
      addTearDown(snapshots.cancel);
      expect(await snapshots.moveNext(), isTrue);

      await messages.upsertAll([
        message('thread', 9),
        message('thread', 10),
        message('thread', 16),
      ]);
      expect(await snapshots.moveNext(), isTrue);

      expect(snapshots.current.hasOlder, isTrue);
      expect(snapshots.current.messages.map((m) => m.serverMessageId), [
        13,
        14,
        15,
        16,
      ]);
    });

    test('should show backfills below a thread that was shown whole', () async {
      await messages.upsertAll([
        for (var i = 11; i <= 13; i++) message('thread', i),
      ]);
      final snapshots = StreamIterator(
        messages.watchByConversation('thread', limit: 3),
      );
      addTearDown(snapshots.cancel);
      expect(await snapshots.moveNext(), isTrue);

      await messages.upsertAll([message('thread', 9), message('thread', 10)]);
      expect(await snapshots.moveNext(), isTrue);

      expect(snapshots.current.hasOlder, isFalse);
      expect(snapshots.current.messages.map((m) => m.serverMessageId), [
        9,
        10,
        11,
        12,
        13,
      ]);
    });

    test(
      'should keep every shown message when an edit rereads the window',
      () async {
        await messages.upsertAll([
          for (var i = 1; i <= 5; i++) message('thread', i),
        ]);
        final snapshots = StreamIterator(
          messages.watchByConversation('thread', limit: 3),
        );
        addTearDown(snapshots.cancel);
        expect(await snapshots.moveNext(), isTrue);
        await messages.upsertAll([message('thread', 6), message('thread', 7)]);
        expect(await snapshots.moveNext(), isTrue);

        await messages.upsert(message('thread', 4, text: 'edited'));
        expect(await snapshots.moveNext(), isTrue);

        expect(snapshots.current.hasOlder, isTrue);
        expect(snapshots.current.messages.map((m) => m.content), [
          'Reply 3',
          'edited',
          'Reply 5',
          'Reply 6',
          'Reply 7',
        ]);
      },
    );

    test(
      'should reach further back when a rewind shortens the window',
      () async {
        await messages.upsertAll([
          for (var i = 1; i <= 6; i++) message('thread', i),
        ]);
        final snapshots = StreamIterator(
          messages.watchByConversation('thread', limit: 3),
        );
        addTearDown(snapshots.cancel);
        expect(await snapshots.moveNext(), isTrue);

        await rewind('thread', lastId: 4);
        expect(await snapshots.moveNext(), isTrue);
        final afterShortRewind = snapshots.current;
        await rewind('thread', lastId: 2);
        expect(await snapshots.moveNext(), isTrue);

        expect(afterShortRewind.messages.map((m) => m.serverMessageId), [
          2,
          3,
          4,
        ]);
        expect(afterShortRewind.hasOlder, isTrue);
        expect(snapshots.current.hasOlder, isFalse);
        expect(snapshots.current.messages.map((m) => m.serverMessageId), [
          1,
          2,
        ]);
      },
    );

    test('should keep reaching back to a message that newer ones pushed '
        'beyond the limit', () async {
      await messages.upsertAll([
        for (var i = 1; i <= 5; i++) message('thread', i),
      ]);
      final left = await messages.watchByConversation('thread', limit: 3).first;
      await messages.upsertAll([
        for (var i = 6; i <= 9; i++) message('thread', i),
      ]);

      final revisited = await messages
          .watchByConversation(
            'thread',
            limit: 3,
            reachingBackTo: left.messages.first,
          )
          .first;

      expect(left.messages.map((m) => m.serverMessageId), [3, 4, 5]);
      expect(revisited.messages.map((m) => m.serverMessageId), [
        3,
        4,
        5,
        6,
        7,
        8,
        9,
      ]);
      expect(revisited.hasOlder, isTrue);
    });

    test('should report nothing older when it reaches back to the first '
        'message of a thread', () async {
      await messages.upsertAll([
        for (var i = 1; i <= 3; i++) message('thread', i),
      ]);
      final whole = await messages
          .watchByConversation('thread', limit: 3)
          .first;
      await messages.upsertAll([
        for (var i = 4; i <= 6; i++) message('thread', i),
      ]);

      final revisited = await messages
          .watchByConversation(
            'thread',
            limit: 3,
            reachingBackTo: whole.messages.first,
          )
          .first;

      expect(revisited.messages.map((m) => m.serverMessageId), [
        1,
        2,
        3,
        4,
        5,
        6,
      ]);
      expect(revisited.hasOlder, isFalse);
    });

    test(
      'should report nothing older once the last cached message is gone',
      () async {
        await messages.upsertAll([
          for (var i = 1; i <= 6; i++) message('thread', i),
        ]);
        final snapshots = StreamIterator(
          messages.watchByConversation('thread', limit: 3),
        );
        addTearDown(snapshots.cancel);
        expect(await snapshots.moveNext(), isTrue);
        final newestPage = snapshots.current;

        await store.deleteConversation('thread');
        expect(await snapshots.moveNext(), isTrue);

        expect(newestPage.hasOlder, isTrue);
        expect(snapshots.current.messages, isEmpty);
        expect(snapshots.current.hasOlder, isFalse);
      },
    );

    test('should place transient messages by time and hide the ones older '
        'than the window', () async {
      IncomingChatMessage notice(String text, int seconds) =>
          IncomingChatMessage(
            conversationId: 'thread',
            role: ChatMessageRole.assistant,
            content: text,
            createdAt: time.add(Duration(seconds: seconds, milliseconds: 500)),
          );
      await messages.upsertAll([
        for (var i = 1; i <= 5; i++) message('thread', i),
        notice('early notice', 1),
        notice('recent notice', 4),
      ]);

      final shown = await messages
          .watchByConversation('thread', limit: 3)
          .first;

      expect(shown.messages.map((m) => m.content), [
        'Reply 3',
        'Reply 4',
        'recent notice',
        'Reply 5',
      ]);
    });
  });
}
