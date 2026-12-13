import 'dart:math' as math;

import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/data/drift_conversation_summary.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftMessageRepository implements MessageRepository {
  const new(this._db);

  final ApolloDatabase _db;

  @override
  Stream<List<ChatMessage>> watchByConversation(String conversationId) {
    final validatedId = validateConversationId(conversationId);
    return _selectOrderedMessagesWithSteps(validatedId)
        .watch()
        .map(_assembleJoinedMessages);
  }

  @override
  Future<List<ChatMessage>> listByConversation(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    final rows = await _selectOrderedMessagesWithSteps(validatedId).get();
    return _assembleJoinedMessages(rows);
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
    final descendingRows = await query.get();
    final orderedRows = descendingRows.reversed.toList(growable: false);
    final stepsByMessageId = await _loadStepsForMessageIds(
      orderedRows.map((row) => row.localId).toList(growable: false),
    );
    return orderedRows
        .map(
          (row) => chatMessageFromRow(
            row,
            steps: stepsByMessageId[row.localId] ?? const [],
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<int?> findLatestServerMessageId(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    final query = _db.select(_db.messagesTable)
      ..where(
        (table) =>
            table.conversationId.equals(validatedId) &
            table.serverMessageId.isNotNull(),
      )
      ..orderBy([(table) => OrderingTerm.desc(table.serverMessageId)])
      ..limit(1);
    final latestRow = await query.getSingleOrNull();
    return latestRow?.serverMessageId;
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
    await _db.transaction(() async {
      for (final message in messages) {
        await _upsertSingle(message);
      }
    });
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
      for (final message in replacement) {
        await _upsertSingle(message);
      }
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

  Future<ChatMessage> _upsertSingle(IncomingChatMessage message) async {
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
    if (match.duplicateLocalId != null) {
      await _deleteRowByLocalId(match.duplicateLocalId!);
    }
    return await _updateExistingRow(
      existing: match.target,
      incoming: message,
      serverMessageId: message.serverMessageId ?? match.target.serverMessageId,
      clientMessageId: message.clientMessageId ?? match.target.clientMessageId,
    );
  }

  Future<({MessageRow target, int? duplicateLocalId})?> _resolveExistingRow(
    IncomingChatMessage message,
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

    if (existingByServer != null) {
      final duplicateId =
          existingByClient != null &&
              existingByClient.localId != existingByServer.localId
          ? existingByClient.localId
          : null;
      return (target: existingByServer, duplicateLocalId: duplicateId);
    }
    if (existingByClient != null) {
      return (target: existingByClient, duplicateLocalId: null);
    }
    return null;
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
    await _replaceMessageSteps(insertedLocalId, initialSteps);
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
    await (_db.update(
      _db.messagesTable,
    )..where((table) => table.localId.equals(existing.localId))).write(
      MessagesTableCompanion(
        conversationId: Value(incoming.conversationId),
        serverMessageId: Value(serverMessageId),
        clientMessageId: Value(clientMessageId),
        role: Value(body.role),
        content: Value(body.content),
        attachmentsJson: Value(encodeMessageAttachments(incoming.attachments)),
        createdAtMs: Value(toUtcEpochMs(incoming.createdAt)),
      ),
    );
    final List<ActivityStep> resolvedSteps;
    final incomingSteps = incoming.steps;
    if (incomingSteps != null) {
      await _replaceMessageSteps(existing.localId, incomingSteps);
      resolvedSteps = incomingSteps;
    } else {
      final loaded = await _loadStepsForMessageIds([existing.localId]);
      resolvedSteps = loaded[existing.localId] ?? const [];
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
      steps: resolvedSteps,
      attachments: incoming.attachments,
    );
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

    await (_db.update(
      _db.conversationsTable,
    )..where((table) => table.id.equals(conversationId))).write(
      ConversationsTableCompanion(
        latestMessageId: Value(newLatestId),
        lastReadMessageId: Value(clampedReadId),
        latestMessagePreview: Value(_preview(latestAny)),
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

  JoinedSelectStatement<HasResultSet, dynamic> _selectOrderedMessagesWithSteps(
    String conversationId,
  ) {
    final messages = _db.messagesTable;
    final steps = _db.activityStepsTable;
    return _db.select(messages).join([
        leftOuterJoin(steps, steps.messageLocalId.equalsExp(messages.localId)),
      ])
      ..where(messages.conversationId.equals(conversationId))
      ..orderBy([
        OrderingTerm.asc(messages.serverMessageId),
        OrderingTerm.asc(messages.createdAtMs),
        OrderingTerm.asc(messages.localId),
        OrderingTerm.asc(steps.stepOrder),
      ]);
  }

  List<ChatMessage> _assembleJoinedMessages(List<TypedResult> rows) {
    final messagesById = <int, MessageRow>{};
    final stepsById = <int, List<ActivityStep>>{};
    for (final row in rows) {
      final messageRow = row.readTable(_db.messagesTable);
      messagesById.putIfAbsent(messageRow.localId, () => messageRow);
      final stepRow = row.readTableOrNull(_db.activityStepsTable);
      if (stepRow != null) {
        stepsById
            .putIfAbsent(messageRow.localId, () => <ActivityStep>[])
            .add(activityStepFromRow(stepRow));
      }
    }
    final ordered = messagesById.values;
    final timeline = ordered.isNotEmpty && ordered.first.serverMessageId == null
        ? _mergeTimelineRows(ordered)
        : ordered;
    return timeline
        .map(
          (row) => chatMessageFromRow(
            row,
            steps: stepsById[row.localId] ?? const [],
          ),
        )
        .toList(growable: false);
  }

  Iterable<MessageRow> _mergeTimelineRows(Iterable<MessageRow> rows) sync* {
    // SQLite sorts null IDs first. Interleave those live messages by time
    // without reordering Hermes history when its clock moves backwards.
    bool isLiveOnly(MessageRow row) => row.serverMessageId == null;
    final live = rows.takeWhile(isLiveOnly).iterator;
    var hasLive = live.moveNext();
    for (final stored in rows.skipWhile(isLiveOnly)) {
      while (hasLive && _precedes(live.current, stored)) {
        yield live.current;
        hasLive = live.moveNext();
      }
      yield stored;
    }
    while (hasLive) {
      yield live.current;
      hasLive = live.moveNext();
    }
  }

  bool _precedes(MessageRow left, MessageRow right) =>
      left.createdAtMs < right.createdAtMs ||
      (left.createdAtMs == right.createdAtMs && left.localId < right.localId);

  Future<Map<int, List<ActivityStep>>> _loadStepsForMessageIds(
    List<int> localIds,
  ) async {
    if (localIds.isEmpty) {
      return const {};
    }
    final stepRows =
        await (_db.select(_db.activityStepsTable)
              ..where((table) => table.messageLocalId.isIn(localIds))
              ..orderBy([
                (table) => OrderingTerm.asc(table.messageLocalId),
                (table) => OrderingTerm.asc(table.stepOrder),
              ]))
            .get();
    final grouped = <int, List<ActivityStep>>{};
    for (final row in stepRows) {
      grouped
          .putIfAbsent(row.messageLocalId, () => <ActivityStep>[])
          .add(activityStepFromRow(row));
    }
    return grouped;
  }

  Future<void> _replaceMessageSteps(
    int messageLocalId,
    List<ActivityStep> steps,
  ) async {
    await (_db.delete(
      _db.activityStepsTable,
    )..where((table) => table.messageLocalId.equals(messageLocalId))).go();
    if (steps.isEmpty) {
      return;
    }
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
