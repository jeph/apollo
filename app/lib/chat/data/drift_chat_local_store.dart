import 'dart:math' as math;

import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/data/drift_conversation_summary.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/inbox/data/drift_inbox_store.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftChatLocalStore implements ChatLocalStore {
  new(
    this._db, {
    DriftMessageRepository? messages,
    DriftOutboxRepository? outbox,
  }) : _inbox = DriftInboxStore(_db),
       _messages = messages ?? DriftMessageRepository(_db),
       _outbox = outbox ?? DriftOutboxRepository(_db);

  final ApolloDatabase _db;
  final DriftInboxStore _inbox;
  final DriftMessageRepository _messages;
  final DriftOutboxRepository _outbox;

  @override
  Stream<List<InboxCard>> watchInbox() => _inbox.watchInbox();

  @override
  Future<void> upsertInboxCards(List<InboxCard> cards) =>
      _inbox.upsertInboxCards(cards);

  @override
  Future<void> markInboxRead(int throughId) => _inbox.markInboxRead(throughId);

  @override
  Future<int?> pendingInboxRead() => _inbox.pendingInboxRead();

  @override
  Future<void> confirmInboxRead(int throughId) =>
      _inbox.confirmInboxRead(throughId);

  @override
  Future<ChatMessage> recordServerMessage(IncomingChatMessage message) {
    return _db.transaction(() => _recordServerMessageInTransaction(message));
  }

  @override
  Future<void> recordHistoryBatch(List<IncomingChatMessage> messages) async {
    if (messages.isEmpty) {
      return;
    }
    await _db.transaction(() async {
      for (final message in messages) {
        await _recordServerMessageInTransaction(message);
      }
    });
  }

  @override
  Future<void> reconcileHistoryPage({
    required String conversationId,
    required int? beforeServerMessageId,
    required List<IncomingChatMessage> messages,
    required bool hasMore,
  }) async {
    final validatedId = validateConversationId(conversationId);
    for (final message in messages) {
      if (message.conversationId != validatedId) {
        throw ArgumentError.value(
          message.conversationId,
          'messages',
          'must match conversationId $validatedId',
        );
      }
      if (message.serverMessageId == null) {
        throw ArgumentError.value(
          message.serverMessageId,
          'messages.serverMessageId',
          'must be non-null for history reconciliation',
        );
      }
    }

    final freshServerIds = <int>{
      for (final message in messages) message.serverMessageId!,
    };
    final firstFreshServerId = freshServerIds.isEmpty
        ? null
        : freshServerIds.reduce(math.min);

    await _db.transaction(() async {
      await _deleteStaleMessagesInWindow(
        conversationId: validatedId,
        beforeServerMessageId: beforeServerMessageId,
        firstFreshServerId: firstFreshServerId,
        freshServerIds: freshServerIds,
        hasMore: hasMore,
      );
      for (final message in messages) {
        await _recordServerMessageInTransaction(message);
      }
      await _messages.recalculateConversationSummary(validatedId);
    });
  }

  Future<ChatMessage> _recordServerMessageInTransaction(
    IncomingChatMessage message,
  ) async {
    if (message.mergedClientMessageIds.isNotEmpty) {
      await (_db.delete(_db.outboxMessagesTable)..where(
            (row) =>
                row.conversationId.equals(message.conversationId) &
                row.clientMessageId.isIn(message.mergedClientMessageIds),
          ))
          .go();
      await (_db.delete(_db.messagesTable)..where(
            (row) =>
                row.conversationId.equals(message.conversationId) &
                row.serverMessageId.isNull() &
                row.clientMessageId.isIn(message.mergedClientMessageIds),
          ))
          .go();
    }
    final stored = await _messages.upsert(message);
    final clientMessageId = message.clientMessageId;
    if (clientMessageId != null) {
      await _outbox.remove(clientMessageId);
    }
    return stored;
  }

  Future<void> _deleteStaleMessagesInWindow({
    required String conversationId,
    required int? beforeServerMessageId,
    required int? firstFreshServerId,
    required Set<int> freshServerIds,
    required bool hasMore,
  }) async {
    await (_db.delete(_db.messagesTable)..where((table) {
          var predicate =
              table.conversationId.equals(conversationId) &
              table.serverMessageId.isNotNull();
          if (beforeServerMessageId != null) {
            predicate =
                predicate &
                table.serverMessageId.isSmallerThanValue(beforeServerMessageId);
          }
          if (firstFreshServerId != null && hasMore) {
            predicate =
                predicate &
                table.serverMessageId.isBiggerOrEqualValue(firstFreshServerId);
          }
          if (freshServerIds.isNotEmpty) {
            predicate =
                predicate & table.serverMessageId.isNotIn(freshServerIds);
          }
          return predicate;
        }))
        .go();
  }

  @override
  Future<void> enqueueLocalMessage({
    required OutboxMessage outboxMessage,
    required DateTime conversationCreatedAt,
  }) {
    return _db.transaction(() async {
      if (outboxMessage.inboxCardId case final cardId?) {
        await _inbox.linkReply(cardId, outboxMessage.conversationId);
      }
      await _outbox.enqueue(outboxMessage);
      await syncConversationActivity(
        _db,
        conversationId: outboxMessage.conversationId,
        content: messagePreviewSource(
          outboxMessage.text,
          outboxMessage.attachments,
        ),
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
        await _inbox.unlinkConversation(existingId);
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
    final preview = switch (summary.latestMessageId) {
      _ when hasPendingOutbox => existing?.latestMessagePreview,
      null => null,
      _ => summary.latestMessagePreview ?? existing?.latestMessagePreview,
    };
    return ConversationsTableCompanion.insert(
      id: summary.conversationId,
      title: Value(summary.title),
      latestMessageId: Value(summary.latestMessageId),
      lastReadMessageId: Value(existing?.lastReadMessageId),
      latestMessagePreview: Value(preview),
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
    await _inbox.unlinkConversation(conversationId);
    await (_db.delete(
      _db.conversationsTable,
    )..where((table) => table.id.equals(conversationId))).go();
  }

  @override
  Future<void> clearCache() => _db.clearCache();

  @override
  Future<void> clearAll() => _db.clearAll();
}
