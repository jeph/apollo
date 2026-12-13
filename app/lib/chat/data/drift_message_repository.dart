import 'dart:math' as math;

import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/data/drift_conversation_summary.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftMessageRepository implements MessageRepository {
  const new(this._db);

  final ApolloDatabase _db;

  @override
  Stream<List<ChatMessage>> watchByConversation(String conversationId) {
    final validatedId = validateConversationId(conversationId);
    final messages = _db.messagesTable;
    final steps = _db.activityStepsTable;
    final updates = _db.tableUpdates(
      TableUpdateQuery.onAllTables([messages, steps]),
    );
    return Stream.multi((sink) {
      var snapshot = const _Timeline();
      final subscription = _seededUpdates(updates)
          .asyncMap((batch) async {
            final append =
                batch.contains(
                  TableUpdate.onTable(messages, kind: UpdateKind.insert),
                ) &&
                batch.every((update) => update.kind == UpdateKind.insert);
            snapshot = await _readTimeline(
              validatedId,
              append ? snapshot : const _Timeline(),
            );
            return snapshot.messages;
          })
          .distinct(listsEqual)
          .listen(sink.add, onError: sink.addError, onDone: sink.close);
      sink
        ..onPause = subscription.pause
        ..onResume = subscription.resume
        ..onCancel = subscription.cancel;
    });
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
    int limit = defaultMessagePageSize,
  }) async {
    final validatedId = validateConversationId(conversationId);
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'must be positive');
    }
    final query = _db.select(_db.messagesTable)
      ..where((table) {
        final inConversation = table.conversationId.equals(validatedId);
        final hasServerId = table.serverMessageId.isNotNull();
        if (beforeServerMessageId == null) {
          return inConversation & hasServerId;
        }
        return inConversation &
            hasServerId &
            table.serverMessageId.isSmallerThanValue(beforeServerMessageId);
      })
      ..orderBy([(table) => OrderingTerm.desc(table.serverMessageId)])
      ..limit(limit);
    return await _db.transaction(() async {
      final descendingRows = await query.get();
      if (descendingRows.isNotEmpty) {
        await _repairCachedReplies(validatedId, descendingRows);
      }
      return await _withSteps(descendingRows.reversed);
    });
  }

  @override
  Future<ChatMessage> upsert(IncomingChatMessage message) {
    return _db.transaction(() => _upsertSingle(message));
  }

  @override
  Future<void> upsertAll(List<IncomingChatMessage> messages) async {
    if (messages.isEmpty) {
      return;
    }
    await _db.transaction(() => _upsertBatch(messages));
  }

  Future<void> _upsertBatch(List<IncomingChatMessage> messages) async {
    final pending = <String, List<MessageRow>>{};
    for (final (index, message) in messages.indexed) {
      final id = message.conversationId;
      if (message.serverMessageId == null) {
        pending.remove(id);
      } else if (message.role == ChatMessageRole.assistant) {
        pending[id] ??= await _pendingReplies(id);
      }
      final candidates = pending[id];
      await _upsertSingle(
        message,
        pending: candidates,
        remaining:
            message.serverMessageId == null || (candidates?.isNotEmpty ?? false)
            ? messages.skip(index + 1)
            : const [],
      );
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

  Future<ChatMessage> _upsertSingle(
    IncomingChatMessage message, {
    List<MessageRow>? pending,
    Iterable<IncomingChatMessage> remaining = const [],
  }) async {
    if (message.serverMessageId == null &&
        message.clientMessageId == null &&
        message.role == ChatMessageRole.assistant &&
        (message.steps?.isNotEmpty ?? false) &&
        message.content.trimLeft().isNotEmpty) {
      final match = await _durableReply(message, remaining);
      if (match != null) return (await _withSteps([match])).single;
    }
    await syncConversationActivity(
      _db,
      conversationId: message.conversationId,
      content: messagePreviewSource(message.content, message.attachments),
      activityAt: message.createdAt,
      serverMessageId: message.serverMessageId,
    );

    final match = await _resolveExistingRow(message, pending, remaining);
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

  Future<MessageRow?> _resolveExistingRow(
    IncomingChatMessage message,
    List<MessageRow>? pending,
    Iterable<IncomingChatMessage> remaining,
  ) async {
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
    final identified = existingByServer ?? existingByClient;
    final serverId = message.serverMessageId;
    if (serverId == null || message.role != ChatMessageRole.assistant) {
      return identified;
    }
    final time = toUtcEpochMs(message.createdAt);

    final candidates =
        pending ??
        await _pendingReplies(
          message.conversationId,
          from: time,
          through: time + _deliveryLagMs,
        );
    if (candidates.isEmpty) return identified;
    final live = await _takePendingReply(
      candidates,
      serverId: serverId,
      serverTime: time,
      content: message.content,
      attachments: encodeMessageAttachments(message.attachments),
      remaining: remaining,
    );
    if (live == null) return identified;
    if (identified == null) return live;
    await _deleteRowByLocalId(live.localId);
    return identified;
  }

  static const int _deliveryLagMs = Duration.millisecondsPerSecond;

  Future<List<MessageRow>> _pendingReplies(
    String id, {
    int? from,
    int? through,
  }) {
    final messages = _db.messagesTable;
    final steps = _db.activityStepsTable;
    final activity = existsQuery(
      _db.select(steps)
        ..where((row) => row.messageLocalId.equalsExp(messages.localId)),
    );
    return (_db.select(messages)..where((row) {
          var predicate =
              row.conversationId.equals(id) &
              row.serverMessageId.isNull() &
              row.clientMessageId.isNull() &
              row.role.equals(storedAssistantRole) &
              activity;
          if (from != null) {
            predicate = predicate & row.createdAtMs.isBiggerOrEqualValue(from);
          }
          if (through != null) {
            predicate =
                predicate & row.createdAtMs.isSmallerOrEqualValue(through);
          }
          return predicate;
        }))
        .get();
  }

  Future<MessageRow?> _takePendingReply(
    List<MessageRow> candidates, {
    required int serverId,
    required int serverTime,
    required String content,
    required String? attachments,
    Iterable<IncomingChatMessage> remaining = const [],
  }) async {
    if (content.trimLeft().isEmpty) return null;
    final live = candidates
        .where(
          (row) =>
              row.createdAtMs >= serverTime &&
              row.createdAtMs <= serverTime + _deliveryLagMs &&
              row.content == content &&
              row.attachmentsJson == attachments,
        )
        .singleOrNull;
    if (live == null) return null;
    if (await _hasConflict(
      live,
      serverId: serverId,
      serverTime: serverTime,
      liveTime: live.createdAtMs,
      remaining: remaining,
    )) {
      return null;
    }
    candidates.remove(live);
    return live;
  }

  Future<MessageRow?> _durableReply(
    IncomingChatMessage message,
    Iterable<IncomingChatMessage> remaining,
  ) async {
    final time = toUtcEpochMs(message.createdAt);
    final attachments = encodeMessageAttachments(message.attachments);
    final matches =
        await (_db.select(_db.messagesTable)
              ..where(
                (row) =>
                    row.conversationId.equals(message.conversationId) &
                    row.serverMessageId.isNotNull() &
                    row.role.equals(storedAssistantRole) &
                    row.createdAtMs.isBetweenValues(
                      time - _deliveryLagMs,
                      time,
                    ) &
                    row.content.equals(message.content) &
                    (attachments == null
                        ? row.attachmentsJson.isNull()
                        : row.attachmentsJson.equals(attachments)),
              )
              ..limit(2))
            .get();
    final match = matches.singleOrNull;
    if (match == null) return null;
    if (await _hasConflict(
      match,
      serverId: match.serverMessageId!,
      serverTime: match.createdAtMs,
      liveTime: time,
      remaining: remaining,
    )) {
      return null;
    }
    return match;
  }

  Future<bool> _hasConflict(
    MessageRow cached, {
    required int serverId,
    required int serverTime,
    required int liveTime,
    required Iterable<IncomingChatMessage> remaining,
  }) async {
    final lower = liveTime - _deliveryLagMs;
    final upper = serverTime + _deliveryLagMs;
    bool conflicts(int? id, int time, ChatMessageRole role, String text) {
      if (id == serverId || time < lower || time > upper) return false;
      if (time >= serverTime && time <= liveTime) return true;
      if (role != ChatMessageRole.assistant || text != cached.content) {
        return false;
      }
      return id == null ? time >= serverTime : time <= liveTime;
    }

    for (final message in remaining) {
      if (message.conversationId != cached.conversationId) continue;
      if (conflicts(
        message.serverMessageId,
        toUtcEpochMs(message.createdAt),
        message.role,
        message.content,
      )) {
        return true;
      }
    }
    final nearby =
        await (_db.select(_db.messagesTable)..where(
              (row) =>
                  row.conversationId.equals(cached.conversationId) &
                  row.createdAtMs.isBetweenValues(lower, upper),
            ))
            .get();
    return nearby.any(
      (row) =>
          row.localId != cached.localId &&
          conflicts(
            row.serverMessageId,
            row.createdAtMs,
            chatMessageRoleFromStorage(row.role),
            row.content,
          ),
    );
  }

  Future<void> _repairCachedReplies(String id, List<MessageRow> rows) async {
    final pending = await _pendingReplies(
      id,
      from: rows.map((row) => row.createdAtMs).reduce(math.min),
      through:
          rows.map((row) => row.createdAtMs).reduce(math.max) + _deliveryLagMs,
    );
    for (final row in rows) {
      if (pending.isEmpty) return;
      if (row.role != storedAssistantRole) continue;
      final live = await _takePendingReply(
        pending,
        serverId: row.serverMessageId!,
        serverTime: row.createdAtMs,
        content: row.content,
        attachments: row.attachmentsJson,
      );
      if (live != null) await _deleteRowByLocalId(live.localId);
    }
  }

  Future<ChatMessage> _insertNewRow(IncomingChatMessage message) async {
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
    return ChatMessage(
      localId: insertedLocalId,
      conversationId: message.conversationId,
      serverMessageId: message.serverMessageId,
      clientMessageId: message.clientMessageId,
      role: message.role,
      content: message.content,
      steeringParts: message.steeringParts,
      createdAt: message.createdAt,
      steps: initialSteps,
      attachments: message.attachments,
    );
  }

  Future<ChatMessage> _updateExistingRow({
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
    final loaded = await _loadStepsForMessageIds([existing.localId]);
    final previous = loaded[existing.localId] ?? const <ActivityStep>[];
    final incomingSteps = incoming.steps;
    if (incomingSteps != null) {
      await _replaceMessageSteps(
        existing.localId,
        previous: previous,
        next: incomingSteps,
      );
    }
    return ChatMessage(
      localId: existing.localId,
      conversationId: incoming.conversationId,
      serverMessageId: serverMessageId,
      clientMessageId: clientMessageId,
      role: incoming.role,
      content: incoming.content,
      steeringParts: incoming.steeringParts,
      createdAt: incoming.createdAt,
      steps: incomingSteps ?? previous,
      attachments: incoming.attachments,
    );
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
    final clampedReadId = _clampReadWatermark(
      currentReadId: conversation.lastReadMessageId,
      latestMessageId: newLatestId,
    );

    final preview = _preview(latestAny);
    if (conversation.latestMessageId == newLatestId &&
        conversation.lastReadMessageId == clampedReadId &&
        conversation.latestMessagePreview == preview) {
      return;
    }
    await (_db.update(
      _db.conversationsTable,
    )..where((table) => table.id.equals(conversationId))).write(
      ConversationsTableCompanion(
        latestMessageId: Value(newLatestId),
        lastReadMessageId: Value(clampedReadId),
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
      if (newest == previous.lastLocalId) return previous;
      final List<MessageRow> rows;
      if (previous.lastLocalId == 0) {
        rows =
            await (_db.select(messages)
                  ..where((row) => row.conversationId.equals(id))
                  ..orderBy([
                    (row) => OrderingTerm.asc(row.serverMessageId),
                    (row) => OrderingTerm.asc(row.createdAtMs),
                    (row) => OrderingTerm.asc(row.localId),
                  ]))
                .get();
      } else {
        // Seek by the autoincrement primary key. The conversation index would
        // scan the entire thread to filter on its trailing local_id column.
        rows = await _db
            .customSelect(
              'SELECT * FROM messages NOT INDEXED '
              'WHERE local_id > ? AND conversation_id = ? '
              'ORDER BY server_message_id, created_at_ms, local_id',
              variables: [Variable(previous.lastLocalId), Variable(id)],
            )
            .map((row) => messages.map(row.data))
            .get();
      }
      if (rows.isEmpty) return _Timeline(previous.messages, newest);
      return previous.add(await _withSteps(rows), newest);
    });
  }

  Future<List<ChatMessage>> _withSteps(Iterable<MessageRow> rows) async {
    final localIds = rows.map((row) => row.localId).toList(growable: false);
    final steps = await _loadStepsForMessageIds(localIds);
    return [
      for (final row in rows)
        chatMessageFromRow(row, steps: steps[row.localId] ?? const []),
    ];
  }

  Future<Map<int, List<ActivityStep>>> _loadStepsForMessageIds(
    List<int> localIds,
  ) async {
    if (localIds.isEmpty) {
      return const {};
    }
    final grouped = <int, List<ActivityStep>>{};
    for (
      var offset = 0;
      offset < localIds.length;
      offset += maxMessagePageSize
    ) {
      final ids = localIds.skip(offset).take(maxMessagePageSize);
      final stepRows =
          await (_db.select(_db.activityStepsTable)
                ..where((table) => table.messageLocalId.isIn(ids))
                ..orderBy([
                  (table) => OrderingTerm.asc(table.messageLocalId),
                  (table) => OrderingTerm.asc(table.stepOrder),
                ]))
              .get();
      for (final row in stepRows) {
        (grouped[row.messageLocalId] ??= []).add(activityStepFromRow(row));
      }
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

final class _Timeline {
  const new([this.messages = const [], this.lastLocalId = 0]);

  final List<ChatMessage> messages;
  final int lastLocalId;

  _Timeline add(List<ChatMessage> incoming, int latest) {
    final firstId = incoming.first.serverMessageId;
    if (firstId != null && messages.isEmpty) return _Timeline(incoming, latest);
    final lastId = messages.lastOrNull?.serverMessageId;
    if (firstId != null &&
        lastId != null &&
        firstId > lastId &&
        !messages.any(_live)) {
      return _Timeline([...messages, ...incoming], latest);
    }

    final live = _merge(messages.where(_live), incoming.where(_live), _byTime);
    final stored = _merge(
      messages.where(_stored),
      incoming.where(_stored),
      (a, b) => a.serverMessageId!.compareTo(b.serverMessageId!),
    );
    return _Timeline(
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
    return order == 0 ? a.localId.compareTo(b.localId) : order;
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

int? _clampReadWatermark({
  required int? currentReadId,
  required int? latestMessageId,
}) {
  if (currentReadId == null || latestMessageId == null) {
    return null;
  }
  return math.min(currentReadId, latestMessageId);
}
