import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/data/drift_conversation_summary.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_history_fingerprint.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

typedef DatabaseTask<T> = Future<T> Function(ApolloDatabase db);
typedef DatabaseTaskRunner = Future<T> Function<T>(
  ApolloDatabase db,
  DatabaseTask<T> task,
);

Future<T> _runInTemporaryIsolate<T>(ApolloDatabase db, DatabaseTask<T> task) =>
    db.computeWithDatabase(connect: ApolloDatabase.new, computation: task);

final class DriftMessageRepository implements MessageRepository {
  new(
    this._db, {
    Sha256Digest? sha256,
    this._runInBackground = _runInTemporaryIsolate,
  }) : _sha256 = sha256 ?? CryptographySha256Digest();

  final ApolloDatabase _db;
  final Sha256Digest _sha256;
  final DatabaseTaskRunner _runInBackground;

  @override
  Stream<MessageWindow> watchByConversation(
    String conversationId, {
    required int limit,
    ChatMessage? reachingBackTo,
  }) {
    final validatedId = validateConversationId(conversationId);
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'must be positive');
    }
    final reached = _floorAt(reachingBackTo);
    final messages = _db.messagesTable;
    final steps = _db.activityStepsTable;
    final updates = _db.tableUpdates(
      TableUpdateQuery.onAllTables([messages, steps]),
    );
    return Stream.multi((sink) {
      var snapshot = _Timeline(limit: limit, floor: reached);
      final subscription = _seededUpdates(updates)
          .asyncMap((batch) async {
            final append =
                batch.contains(
                  TableUpdate.onTable(messages, kind: UpdateKind.insert),
                ) &&
                batch.every((update) => update.kind == UpdateKind.insert);
            snapshot = await _readTimeline(
              validatedId,
              append ? snapshot : snapshot.unread(),
            );
            return snapshot.window;
          })
          .distinct()
          .listen(sink.add, onError: sink.addError, onDone: sink.close);
      sink
        ..onPause = subscription.pause
        ..onResume = subscription.resume
        ..onCancel = subscription.cancel;
    });
  }

  _Floor? _floorAt(ChatMessage? message) {
    if (message == null) return null;
    final serverMessageId = message.serverMessageId;
    if (serverMessageId == null) {
      throw ArgumentError.value(
        message,
        'reachingBackTo',
        'must be a message Hermes recorded',
      );
    }
    return (
      serverMessageId: serverMessageId,
      createdAtMs: toUtcEpochMs(message.createdAt),
    );
  }

  Stream<Set<TableUpdate>> _seededUpdates(Stream<Set<TableUpdate>> updates) {
    return Stream.multi((events) {
      events.add(const {});
      final sub = updates.listen(
        events.add,
        onError: events.addError,
        onDone: events.close,
      );
      events.onCancel = sub.cancel;
    });
  }

  @override
  Future<List<ChatMessage>> listByConversation(String conversationId) async {
    final snapshot = await _readTimeline(
      validateConversationId(conversationId),
      const _Timeline(),
    );
    return snapshot.messages;
  }

  @override
  Future<List<ChatMessage>> listPage(
    String conversationId, {
    int? beforeServerMessageId,
    int? afterServerMessageId,
    int limit = defaultMessagePageSize,
  }) async {
    final validatedId = validateConversationId(conversationId);
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'must be positive');
    }
    if (beforeServerMessageId != null && afterServerMessageId != null) {
      throw ArgumentError(
        'beforeServerMessageId and afterServerMessageId '
        'cannot be used together',
      );
    }
    return await _db.transaction(() async {
      final rows = await _pageRows(
        validatedId,
        beforeServerMessageId: beforeServerMessageId,
        afterServerMessageId: afterServerMessageId,
        limit: limit,
      );
      return await _withStoredActivity(rows);
    });
  }

  Future<List<MessageRow>> _pageRows(
    String conversationId, {
    required int? beforeServerMessageId,
    required int? afterServerMessageId,
    required int limit,
  }) async {
    final readsForward = afterServerMessageId != null;
    final query = _db.select(_db.messagesTable)
      ..where(
        (table) => Expression.and([
          table.conversationId.equals(conversationId),
          table.serverMessageId.isNotNull(),
          if (beforeServerMessageId != null)
            table.serverMessageId.isSmallerThanValue(beforeServerMessageId),
          if (afterServerMessageId != null)
            table.serverMessageId.isBiggerThanValue(afterServerMessageId),
        ]),
      )
      ..orderBy([
        (table) => OrderingTerm(
          expression: table.serverMessageId,
          mode: readsForward ? OrderingMode.asc : OrderingMode.desc,
        ),
      ])
      ..limit(limit);
    final rows = await query.get();
    return readsForward ? rows : rows.reversed.toList(growable: false);
  }

  @override
  Future<List<ActivityStep>> listSteps(int messageLocalId) async {
    final steps = await _loadStepsForMessageIds([messageLocalId]);
    return steps[messageLocalId] ?? const [];
  }

  @override
  Future<SavedHistoryPage?> describePage(
    String conversationId, {
    required int limit,
    int? beforeServerMessageId,
  }) => _runInBackground(
    _db,
    _description(
      validateConversationId(conversationId),
      beforeServerMessageId: beforeServerMessageId,
      limit: limit,
      sha256: _sha256,
    ),
  );

  // Static, because an isolate can't receive a closure that holds a database.
  static DatabaseTask<SavedHistoryPage?> _description(
    String conversationId, {
    required int? beforeServerMessageId,
    required int limit,
    required Sha256Digest sha256,
  }) =>
      (db) => DriftMessageRepository(db, sha256: sha256)._describe(
        conversationId,
        beforeServerMessageId: beforeServerMessageId,
        limit: limit,
      );

  Future<SavedHistoryPage?> _describe(
    String conversationId, {
    required int? beforeServerMessageId,
    required int limit,
  }) async {
    final messages = await _db.transaction(() async {
      final rows = await _pageRows(
        conversationId,
        beforeServerMessageId: beforeServerMessageId,
        afterServerMessageId: null,
        limit: limit,
      );
      final steps = await _loadStepsForMessageIds([
        for (final row in rows) row.localId,
      ]);
      return [
        for (final row in rows)
          chatMessageFromRow(row, steps: steps[row.localId] ?? const []),
      ];
    });
    if (messages.isEmpty) return null;
    return (
      oldestServerMessageId: messages.first.serverMessageId!,
      fingerprint: await computeHistoryPageFingerprint(
        messages,
        sha256: _sha256,
      ),
    );
  }

  @override
  Future<List<MessageMatch>> search(String query) async {
    final words = WordQuery(query);
    if (words.terms.isEmpty) return const [];
    final messages = _db.messagesTable;
    final candidates = _db.select(messages)
      ..where(
        (table) => Expression.and([
          table.serverMessageId.isNotNull(),
          for (final term in words.terms)
            if (_ascii.hasMatch(term)) table.content.contains(term),
        ]),
      )
      ..orderBy([(table) => OrderingTerm.desc(table.serverMessageId)]);
    final newest = <String, (MessageRow, String)>{};
    final counts = <String, int>{};
    for (final row in await candidates.get()) {
      final text = messageTextFromRow(row);
      if (!words.matches(text)) continue;
      final id = row.conversationId;
      newest[id] ??= (row, text);
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return [
      for (final MapEntry(key: id, value: (row, text)) in newest.entries)
        MessageMatch(
          conversationId: id,
          messageId: row.serverMessageId!,
          role: chatMessageRoleFromStorage(row.role),
          sentAt: fromUtcEpochMs(row.createdAtMs),
          matchCount: counts[id]!,
          snippet: words.excerpt(text),
        ),
    ];
  }

  static final _ascii = RegExp(r'^[\x00-\x7F]+$');

  @override
  Future<ChatMessage> upsert(IncomingChatMessage message) {
    return _db.transaction(() async {
      final localId = await _upsertSingle(message);
      final row = await (_db.select(
        _db.messagesTable,
      )..where((table) => table.localId.equals(localId))).getSingle();
      return (await _withStoredActivity([row])).single;
    });
  }

  @override
  Future<void> upsertAll(List<IncomingChatMessage> messages) async {
    if (messages.isEmpty) {
      return;
    }
    await _db.transaction(() => _upsertBatch(messages));
  }

  Future<void> _upsertBatch(List<IncomingChatMessage> messages) async {
    for (final message in messages) {
      await _upsertSingle(message);
    }
  }

  @override
  Future<void> replaceServerRange({
    required String conversationId,
    required int minServerMessageId,
    required int maxServerMessageId,
    required List<IncomingChatMessage> replacement,
  }) async {
    final validatedId = validateConversationId(conversationId);
    _validateRangeReplacement(
      conversationId: validatedId,
      minServerMessageId: minServerMessageId,
      maxServerMessageId: maxServerMessageId,
      replacement: replacement,
    );

    await _db.transaction(() async {
      await (_db.delete(_db.messagesTable)..where(
            (table) =>
                table.conversationId.equals(validatedId) &
                table.serverMessageId.isBiggerOrEqualValue(minServerMessageId) &
                table.serverMessageId.isSmallerOrEqualValue(maxServerMessageId),
          ))
          .go();
      await _upsertBatch(replacement);
      await recalculateConversationSummary(validatedId);
    });
  }

  @override
  Future<void> deleteAfterServerMessageId(
    String conversationId, {
    required int serverMessageId,
  }) async {
    final validatedId = validateConversationId(conversationId);
    await _db.transaction(() async {
      await (_db.delete(_db.messagesTable)..where(
            (table) =>
                table.conversationId.equals(validatedId) &
                table.serverMessageId.isBiggerThanValue(serverMessageId),
          ))
          .go();
      await recalculateConversationSummary(validatedId);
    });
  }

  Future<int> _upsertSingle(IncomingChatMessage message) async {
    await syncConversationActivity(
      _db,
      conversationId: message.conversationId,
      content: messagePreviewSource(message.content, message.attachments),
      activityAt: message.createdAt,
      serverMessageId: message.serverMessageId,
    );

    final match = await _resolveExistingRow(message);
    if (match == null) {
      return await _insertNewRow(message);
    }
    return await _updateExistingRow(
      existing: match,
      incoming: message,
      serverMessageId: message.serverMessageId ?? match.serverMessageId,
      clientMessageId: message.clientMessageId ?? match.clientMessageId,
    );
  }

  Future<MessageRow?> _resolveExistingRow(IncomingChatMessage message) async {
    final existingByServer = message.serverMessageId == null
        ? null
        : await _findByServerId(
            message.conversationId,
            message.serverMessageId!,
          );
    final existingByClient = message.clientMessageId == null
        ? null
        : await _findByClientId(message.clientMessageId!);

    if (existingByServer != null &&
        existingByClient != null &&
        existingByClient.localId != existingByServer.localId) {
      await _deleteRowByLocalId(existingByClient.localId);
    }
    return existingByServer ?? existingByClient;
  }

  Future<int> _insertNewRow(IncomingChatMessage message) async {
    final body = messageBodyToStorage(message);
    final insertedLocalId = await _db
        .into(_db.messagesTable)
        .insert(
          MessagesTableCompanion.insert(
            conversationId: message.conversationId,
            serverMessageId: Value(message.serverMessageId),
            clientMessageId: Value(message.clientMessageId),
            role: body.role,
            content: body.content,
            attachmentsJson: Value(
              encodeMessageAttachments(message.attachments),
            ),
            createdAtMs: toUtcEpochMs(message.createdAt),
          ),
        );
    final initialSteps = message.steps ?? const <ActivityStep>[];
    if (initialSteps.isNotEmpty) {
      await _insertMessageSteps(insertedLocalId, initialSteps);
    }
    return insertedLocalId;
  }

  Future<int> _updateExistingRow({
    required MessageRow existing,
    required IncomingChatMessage incoming,
    required int? serverMessageId,
    required String? clientMessageId,
  }) async {
    final body = messageBodyToStorage(incoming);
    final next = MessageRow(
      localId: existing.localId,
      conversationId: incoming.conversationId,
      serverMessageId: serverMessageId,
      clientMessageId: clientMessageId,
      role: body.role,
      content: body.content,
      attachmentsJson: encodeMessageAttachments(incoming.attachments),
      createdAtMs: toUtcEpochMs(incoming.createdAt),
    );
    if (next != existing) {
      await _db.update(_db.messagesTable).replace(next);
    }
    if (incoming.steps case final steps?) {
      await _replaceMessageSteps(
        existing.localId,
        previous: await listSteps(existing.localId),
        next: steps,
      );
    }
    return existing.localId;
  }

  Future<void> _replaceMessageSteps(
    int messageLocalId, {
    required List<ActivityStep> previous,
    required List<ActivityStep> next,
  }) async {
    if (listsEqual(previous, next)) return;
    await (_db.delete(
      _db.activityStepsTable,
    )..where((table) => table.messageLocalId.equals(messageLocalId))).go();
    if (next.isEmpty) return;
    await _insertMessageSteps(messageLocalId, next);
    if (previous.isNotEmpty) return;
    _db.notifyUpdates({
      TableUpdate.onTable(_db.activityStepsTable, kind: UpdateKind.update),
    });
  }

  Future<void> recalculateConversationSummary(String conversationId) async {
    final conversation = await (_db.select(
      _db.conversationsTable,
    )..where((table) => table.id.equals(conversationId))).getSingleOrNull();
    if (conversation == null) {
      return;
    }

    final latestPersisted =
        await (_db.select(_db.messagesTable)
              ..where(
                (table) =>
                    table.conversationId.equals(conversationId) &
                    table.serverMessageId.isNotNull(),
              )
              ..orderBy([(table) => OrderingTerm.desc(table.serverMessageId)])
              ..limit(1))
            .getSingleOrNull();

    final latestAny =
        latestPersisted ??
        await (_db.select(_db.messagesTable)
              ..where((table) => table.conversationId.equals(conversationId))
              ..orderBy([
                (table) => OrderingTerm.desc(table.createdAtMs),
                (table) => OrderingTerm.desc(table.localId),
              ])
              ..limit(1))
            .getSingleOrNull();

    final newLatestId = latestPersisted?.serverMessageId;

    final preview = _preview(latestAny);
    if (conversation.latestMessageId == newLatestId &&
        conversation.latestMessagePreview == preview) {
      return;
    }
    await (_db.update(
      _db.conversationsTable,
    )..where((table) => table.id.equals(conversationId))).write(
      ConversationsTableCompanion(
        latestMessageId: Value(newLatestId),
        latestMessagePreview: Value(preview),
      ),
    );
  }

  String? _preview(MessageRow? row) {
    if (row == null) return null;
    final parts = steeringPartsFromRow(row);
    if (parts.isNotEmpty) return deriveMessagePreview(parts.join('\n'));
    if (row.content.trimLeft().isNotEmpty) {
      return deriveMessagePreview(row.content);
    }
    return deriveMessagePreview(
      messagePreviewSource(
        row.content,
        decodeMessageAttachments(row.attachmentsJson),
      ),
    );
  }

  Future<MessageRow?> _findByServerId(
    String conversationId,
    int serverMessageId,
  ) {
    return (_db.select(_db.messagesTable)..where(
          (table) =>
              table.conversationId.equals(conversationId) &
              table.serverMessageId.equals(serverMessageId),
        ))
        .getSingleOrNull();
  }

  Future<MessageRow?> _findByClientId(String clientMessageId) {
    return (_db.select(_db.messagesTable)
          ..where((table) => table.clientMessageId.equals(clientMessageId)))
        .getSingleOrNull();
  }

  Future<void> _deleteRowByLocalId(int localId) async {
    await (_db.delete(
      _db.messagesTable,
    )..where((table) => table.localId.equals(localId))).go();
  }

  Future<_Timeline> _readTimeline(String id, _Timeline previous) {
    return _db.transaction(() async {
      final messages = _db.messagesTable;
      final maxId = messages.localId.max();
      final newest = await (_db.selectOnly(
        messages,
      )..addColumns([maxId])).map((row) => row.read(maxId) ?? 0).getSingle();
      if (newest == 0) return _Timeline(limit: previous.limit);
      if (newest == previous.lastLocalId) return previous;
      if (previous.lastLocalId == 0) {
        final floor = await _findFloor(id, previous);
        final rows =
            await (_db.select(messages)
                  ..where((row) => _isInWindow(row, id, floor))
                  ..orderBy([
                    (row) => OrderingTerm.asc(row.serverMessageId),
                    (row) => OrderingTerm.asc(row.createdAtMs),
                    (row) => OrderingTerm.asc(row.localId),
                  ]))
                .get();
        return _Timeline(
          limit: floor == null ? null : previous.limit,
          floor: floor,
        ).add(await _withStoredActivity(rows), newest);
      }
      // Seek by the autoincrement primary key. The conversation index would
      // scan the entire thread to filter on its trailing local_id column.
      final appended = await _db
          .customSelect(
            'SELECT * FROM messages NOT INDEXED '
            'WHERE local_id > ? AND conversation_id = ? '
            'ORDER BY server_message_id, created_at_ms, local_id',
            variables: [Variable(previous.lastLocalId), Variable(id)],
          )
          .map((row) => messages.map(row.data))
          .get();
      return previous.add(
        await _withStoredActivity(appended.where(previous.reaches)),
        newest,
      );
    });
  }

  Future<_Floor?> _findFloor(String id, _Timeline previous) async {
    final limit = previous.limit;
    if (limit == null) return null;
    final messages = _db.messagesTable;
    final oldest =
        await (_db.selectOnly(messages)
              ..addColumns([messages.serverMessageId, messages.createdAtMs])
              ..where(
                messages.conversationId.equals(id) &
                    messages.serverMessageId.isNotNull(),
              )
              ..orderBy([OrderingTerm.desc(messages.serverMessageId)])
              ..limit(2, offset: limit - 1))
            .map(
              (row) => (
                serverMessageId: row.read(messages.serverMessageId)!,
                createdAtMs: row.read(messages.createdAtMs)!,
              ),
            )
            .get();
    if (oldest.length < 2) return null;
    final reached = previous.floor;
    if (reached == null ||
        reached.serverMessageId >= oldest.first.serverMessageId) {
      return oldest.first;
    }
    final older =
        await (_db.selectOnly(messages)
              ..addColumns([messages.localId])
              ..where(
                messages.conversationId.equals(id) &
                    messages.serverMessageId.isSmallerThanValue(
                      reached.serverMessageId,
                    ),
              )
              ..limit(1))
            .get();
    return older.isEmpty ? null : reached;
  }

  Expression<bool> _isInWindow(
    $MessagesTableTable row,
    String id,
    _Floor? floor,
  ) {
    final inThread = row.conversationId.equals(id);
    if (floor == null) return inThread;
    return inThread &
        (row.serverMessageId.isBiggerOrEqualValue(floor.serverMessageId) |
            (row.serverMessageId.isNull() &
                row.createdAtMs.isBiggerOrEqualValue(floor.createdAtMs)));
  }

  Future<List<ChatMessage>> _withStoredActivity(
    Iterable<MessageRow> rows,
  ) async {
    final localIds = rows.map((row) => row.localId).toList(growable: false);
    final activity = await _loadStoredActivity(localIds);
    return [
      for (final row in rows)
        chatMessageFromRow(row, storedActivity: activity[row.localId]),
    ];
  }

  Future<Map<int, StoredActivity>> _loadStoredActivity(
    List<int> localIds,
  ) async {
    final steps = _db.activityStepsTable;
    final stepCount = steps.localId.count();
    final revision = steps.localId.max();
    final activity = <int, StoredActivity>{};
    for (
      var offset = 0;
      offset < localIds.length;
      offset += maxMessagePageSize
    ) {
      final ids = localIds.skip(offset).take(maxMessagePageSize);
      final rows =
          await (_db.selectOnly(steps)
                ..addColumns([steps.messageLocalId, stepCount, revision])
                ..where(steps.messageLocalId.isIn(ids))
                ..groupBy([steps.messageLocalId]))
              .get();
      for (final row in rows) {
        activity[row.read(steps.messageLocalId)!] = (
          stepCount: row.read(stepCount)!,
          revision: row.read(revision)!,
        );
      }
    }
    return activity;
  }

  Future<Map<int, List<ActivityStep>>> _loadStepsForMessageIds(
    List<int> localIds,
  ) async {
    final rows =
        await (_db.select(_db.activityStepsTable)
              ..where((table) => table.messageLocalId.isIn(localIds))
              ..orderBy([
                (table) => OrderingTerm.asc(table.messageLocalId),
                (table) => OrderingTerm.asc(table.stepOrder),
              ]))
            .get();
    final grouped = <int, List<ActivityStep>>{};
    for (final row in rows) {
      (grouped[row.messageLocalId] ??= []).add(activityStepFromRow(row));
    }
    return grouped;
  }

  Future<void> _insertMessageSteps(
    int messageLocalId,
    List<ActivityStep> steps,
  ) async {
    await _db.batch((batch) {
      batch.insertAll(_db.activityStepsTable, [
        for (var index = 0; index < steps.length; index++)
          activityStepToCompanion(
            messageLocalId: messageLocalId,
            stepOrder: index,
            step: steps[index],
          ),
      ], mode: InsertMode.insertOrReplace);
    });
  }
}

typedef _Floor = ({int serverMessageId, int createdAtMs});

final class _Timeline {
  const new({
    this.limit,
    this.floor,
    this.messages = const [],
    this.lastLocalId = 0,
  });

  final int? limit;
  final _Floor? floor;
  final List<ChatMessage> messages;
  final int lastLocalId;

  MessageWindow get window =>
      MessageWindow(messages: messages, hasOlder: floor != null);

  _Timeline unread() => _Timeline(limit: limit, floor: floor);

  bool reaches(MessageRow row) {
    final floor = this.floor;
    if (floor == null) return true;
    final serverMessageId = row.serverMessageId;
    return serverMessageId == null
        ? row.createdAtMs >= floor.createdAtMs
        : serverMessageId >= floor.serverMessageId;
  }

  _Timeline _showing(List<ChatMessage> messages, int latest) => _Timeline(
    limit: limit,
    floor: floor,
    messages: messages,
    lastLocalId: latest,
  );

  _Timeline add(List<ChatMessage> incoming, int latest) {
    if (incoming.isEmpty) return _showing(messages, latest);
    final firstId = incoming.first.serverMessageId;
    if (firstId != null && messages.isEmpty) return _showing(incoming, latest);
    final lastId = messages.lastOrNull?.serverMessageId;
    if (firstId != null &&
        lastId != null &&
        firstId > lastId &&
        !messages.any(_live)) {
      return _showing([...messages, ...incoming], latest);
    }

    final live = _merge(messages.where(_live), incoming.where(_live), _byTime);
    final stored = _merge(
      messages.where(_stored),
      incoming.where(_stored),
      (a, b) => a.serverMessageId!.compareTo(b.serverMessageId!),
    );
    return _showing(
      _merge(live, stored, _byTime).toList(growable: false),
      latest,
    );
  }

  static bool _live(ChatMessage message) => message.serverMessageId == null;
  static bool _stored(ChatMessage message) => message.serverMessageId != null;

  static Iterable<ChatMessage> _merge(
    Iterable<ChatMessage> left,
    Iterable<ChatMessage> right,
    Comparator<ChatMessage> compare,
  ) sync* {
    final cursor = left.iterator;
    var hasLeft = cursor.moveNext();
    for (final message in right) {
      while (hasLeft && compare(cursor.current, message) < 0) {
        yield cursor.current;
        hasLeft = cursor.moveNext();
      }
      yield message;
    }
    while (hasLeft) {
      yield cursor.current;
      hasLeft = cursor.moveNext();
    }
  }

  static int _byTime(ChatMessage a, ChatMessage b) {
    final order = a.createdAt.compareTo(b.createdAt);
    return order == 0 ? a.localId!.compareTo(b.localId!) : order;
  }
}

void _validateRangeReplacement({
  required String conversationId,
  required int minServerMessageId,
  required int maxServerMessageId,
  required List<IncomingChatMessage> replacement,
}) {
  if (minServerMessageId > maxServerMessageId) {
    throw ArgumentError(
      'minServerMessageId ($minServerMessageId) must not exceed '
      'maxServerMessageId ($maxServerMessageId)',
    );
  }
  for (final message in replacement) {
    if (message.conversationId != conversationId) {
      throw ArgumentError.value(
        message.conversationId,
        'replacement',
        'must match conversationId $conversationId',
      );
    }
    final serverId = message.serverMessageId;
    if (serverId == null ||
        serverId < minServerMessageId ||
        serverId > maxServerMessageId) {
      throw ArgumentError.value(
        serverId,
        'replacement.serverMessageId',
        'must fall within [$minServerMessageId, $maxServerMessageId]',
      );
    }
  }
}
