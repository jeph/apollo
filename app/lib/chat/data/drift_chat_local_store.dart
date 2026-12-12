import 'dart:math' as math;

import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/data/drift_conversation_summary.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftChatLocalStore implements ChatLocalStore {
  new(
    this._db, {
    DriftMessageRepository? messages,
    DriftOutboxRepository? outbox,
  }) : _messages = messages ?? DriftMessageRepository(_db),
       _outbox = outbox ?? DriftOutboxRepository(_db);

  final ApolloDatabase _db;
  final DriftMessageRepository _messages;
  final DriftOutboxRepository _outbox;

  @override
  Future<ChatMessage> recordServerMessage(IncomingChatMessage message) {
    return _db.transaction(() async {
      final stored = await _messages.upsert(message);
      final clientMessageId = message.clientMessageId;
      if (clientMessageId != null) {
        await _outbox.remove(clientMessageId);
      }
      return stored;
    });
  }

  @override
  Future<void> enqueueLocalMessage({
    required OutboxMessage outboxMessage,
    required DateTime conversationCreatedAt,
  }) {
    return _db.transaction(() async {
      await _outbox.enqueue(outboxMessage);
      await syncConversationActivity(
        _db,
        conversationId: outboxMessage.conversationId,
        content: outboxMessage.text,
        activityAt: outboxMessage.createdAt,
        conversationCreatedAt: conversationCreatedAt,
      );
    });
  }

  @override
  Future<Set<String>> reconcileSyncedConversations(
    List<ChatConversationSummary> summaries,
  ) {
    return _db.transaction(() async {
      final existingRows = await _db.select(_db.conversationsTable).get();
      final existingById = <String, ConversationRow>{
        for (final row in existingRows) row.id: row,
      };
      final outboxRows = await _db.select(_db.outboxMessagesTable).get();
      final outboxConversationIds = <String>{
        for (final row in outboxRows) row.conversationId,
      };

      final syncedIds = {
        for (final summary in summaries) summary.conversationId,
      };
      final companions = [
        for (final summary in summaries)
          _syncedConversationCompanion(
            summary: summary,
            existing: existingById[summary.conversationId],
            hasPendingOutbox: outboxConversationIds.contains(
              summary.conversationId,
            ),
          ),
      ];

      if (companions.isNotEmpty) {
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(_db.conversationsTable, companions);
        });
      }

      final deletedIds = <String>{};
      for (final existingId in existingById.keys) {
        if (syncedIds.contains(existingId) ||
            outboxConversationIds.contains(existingId)) {
          continue;
        }
        await (_db.delete(
          _db.conversationsTable,
        )..where((table) => table.id.equals(existingId))).go();
        deletedIds.add(existingId);
      }

      return deletedIds;
    });
  }

  ConversationsTableCompanion _syncedConversationCompanion({
    required ChatConversationSummary summary,
    required ConversationRow? existing,
    required bool hasPendingOutbox,
  }) {
    final summaryUpdatedAtMs = toUtcEpochMs(summary.updatedAt);
    final effectiveUpdatedAtMs = existing != null && hasPendingOutbox
        ? math.max(existing.updatedAtMs, summaryUpdatedAtMs)
        : summaryUpdatedAtMs;
    return ConversationsTableCompanion.insert(
      id: summary.conversationId,
      title: Value(summary.title),
      latestMessageId: Value(summary.latestMessageId),
      lastReadMessageId: Value(existing?.lastReadMessageId),
      latestMessagePreview: Value(existing?.latestMessagePreview),
      createdAtMs: toUtcEpochMs(summary.createdAt),
      updatedAtMs: effectiveUpdatedAtMs,
    );
  }

  @override
  Future<void> applyConversationEvent(ChatConversationEvent event) {
    return _db.transaction(() async {
      if (event.action == ChatConversationAction.deleted) {
        await _deleteConversationInTransaction(event.conversationId);
        return;
      }

      final existing =
          await (_db.select(_db.conversationsTable)
                ..where((table) => table.id.equals(event.conversationId)))
              .getSingleOrNull();
      if (existing == null) {
        await _db
            .into(_db.conversationsTable)
            .insert(
              ConversationsTableCompanion.insert(
                id: event.conversationId,
                title: Value(event.title),
                latestMessageId: Value(event.latestMessageId),
                createdAtMs: toUtcEpochMs(event.createdAt ?? event.timestamp),
                updatedAtMs: toUtcEpochMs(event.updatedAt ?? event.timestamp),
              ),
            );
        return;
      }

      final eventUpdatedAt = event.updatedAt;
      final nextUpdatedAtMs = eventUpdatedAt == null
          ? null
          : math.max(existing.updatedAtMs, toUtcEpochMs(eventUpdatedAt));
      await (_db.update(
        _db.conversationsTable,
      )..where((table) => table.id.equals(event.conversationId))).write(
        ConversationsTableCompanion(
          title: event.title == null
              ? const Value.absent()
              : Value(event.title),
          latestMessageId: event.latestMessageId == null
              ? const Value.absent()
              : Value(event.latestMessageId),
          updatedAtMs: nextUpdatedAtMs == null
              ? const Value.absent()
              : Value(nextUpdatedAtMs),
        ),
      );
    });
  }

  @override
  Future<void> deleteConversation(String conversationId) {
    final validatedId = validateConversationId(conversationId);
    return _db.transaction(() => _deleteConversationInTransaction(validatedId));
  }

  Future<void> _deleteConversationInTransaction(String conversationId) async {
    await _outbox.deleteByConversation(conversationId);
    await (_db.delete(
      _db.conversationsTable,
    )..where((table) => table.id.equals(conversationId))).go();
  }

  @override
  Future<void> clearCache() => _db.clearCache();

  @override
  Future<void> clearAll() => _db.clearAll();
}
