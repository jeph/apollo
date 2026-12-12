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
    return _selectOrderedMessages(validatedId)
        .watch()
        .map((rows) => rows.map(chatMessageFromRow).toList(growable: false));
  }

  @override
  Future<List<ChatMessage>> listByConversation(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    final rows = await _selectOrderedMessages(validatedId).get();
    return rows.map(chatMessageFromRow).toList(growable: false);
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
    return descendingRows.reversed
        .map(chatMessageFromRow)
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
      await _recalculateConversationSummary(validatedId);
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
      await _recalculateConversationSummary(validatedId);
    });
  }

  Future<ChatMessage> _upsertSingle(IncomingChatMessage message) async {
    await syncConversationActivity(
      _db,
      conversationId: message.conversationId,
      content: message.content,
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
    final insertedLocalId = await _db
        .into(_db.messagesTable)
        .insert(
          MessagesTableCompanion.insert(
            conversationId: message.conversationId,
            serverMessageId: Value(message.serverMessageId),
            clientMessageId: Value(message.clientMessageId),
            role: chatMessageRoleToStorage(message.role),
            content: message.content,
            createdAtMs: toUtcEpochMs(message.createdAt),
          ),
        );
    return ChatMessage(
      localId: insertedLocalId,
      conversationId: message.conversationId,
      serverMessageId: message.serverMessageId,
      clientMessageId: message.clientMessageId,
      role: message.role,
      content: message.content,
      createdAt: message.createdAt,
    );
  }

  Future<ChatMessage> _updateExistingRow({
    required MessageRow existing,
    required IncomingChatMessage incoming,
    required int? serverMessageId,
    required String? clientMessageId,
  }) async {
    await (_db.update(
      _db.messagesTable,
    )..where((table) => table.localId.equals(existing.localId))).write(
      MessagesTableCompanion(
        conversationId: Value(incoming.conversationId),
        serverMessageId: Value(serverMessageId),
        clientMessageId: Value(clientMessageId),
        role: Value(chatMessageRoleToStorage(incoming.role)),
        content: Value(incoming.content),
        createdAtMs: Value(toUtcEpochMs(incoming.createdAt)),
      ),
    );
    return ChatMessage(
      localId: existing.localId,
      conversationId: incoming.conversationId,
      serverMessageId: serverMessageId,
      clientMessageId: clientMessageId,
      role: incoming.role,
      content: incoming.content,
      createdAt: incoming.createdAt,
    );
  }

  Future<void> _recalculateConversationSummary(String conversationId) async {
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
        latestMessagePreview: Value(
          latestAny == null ? null : deriveMessagePreview(latestAny.content),
        ),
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

  SimpleSelectStatement<$MessagesTableTable, MessageRow> _selectOrderedMessages(
    String conversationId,
  ) {
    return _db.select(_db.messagesTable)
      ..where((table) => table.conversationId.equals(conversationId))
      ..orderBy([
        (table) => OrderingTerm.asc(
          CaseWhenExpression<int>(
            cases: [
              CaseWhen(table.serverMessageId.isNull(), then: const Constant(1)),
            ],
            orElse: const Constant(0),
          ),
        ),
        (table) => OrderingTerm.asc(table.serverMessageId),
        (table) => OrderingTerm.asc(table.createdAtMs),
        (table) => OrderingTerm.asc(table.localId),
      ]);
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
