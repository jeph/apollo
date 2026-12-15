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
  Future<({String? conversationCursor, int inboxRevision})>
  syncPosition() async {
    final position = await _db.select(_db.syncPositionTable).getSingleOrNull();
    return (
      conversationCursor: position?.conversationCursor,
      inboxRevision: position?.inboxRevision ?? 0,
    );
  }

  Future<void> _savePosition({
    Value<String?> conversationCursor = const Value.absent(),
    Value<int> inboxRevision = const Value.absent(),
  }) async {
    final change = SyncPositionTableCompanion(
      id: const Value(1),
      conversationCursor: conversationCursor,
      inboxRevision: inboxRevision,
    );
    await _db
        .into(_db.syncPositionTable)
        .insert(
          change,
          onConflict: DoUpdate.withExcluded(
            (_, _) => change,
            where: (current, next) => conversationCursor.present
                ? current.conversationCursor.isNotExp(next.conversationCursor)
                : current.inboxRevision.isNotExp(next.inboxRevision),
          ),
        );
  }

  @override
  Stream<List<InboxCard>> watchInbox() => _inbox.watchInbox();

  @override
  Future<void> upsertInboxCards(List<InboxCard> cards) =>
      _inbox.upsertInboxCards(cards);

  @override
  Future<void> applyInboxPage(List<InboxCard> cards, {required int revision}) {
    return _db.transaction(() async {
      await _inbox.upsertInboxCards(cards);
      await _savePosition(inboxRevision: Value(revision));
    });
  }

  @override
  Future<void> markInboxRead(int throughId) => _inbox.markInboxRead(throughId);

  @override
  Future<int?> inboxReadThrough() => _inbox.readThrough();

  @override
  Future<int?> pendingInboxRead() => _inbox.pendingInboxRead();

  @override
  Future<void> confirmInboxRead(int throughId) =>
      _inbox.confirmInboxRead(throughId);

  @override
  Future<ChatMessage> recordServerMessage(IncomingChatMessage message) {
    return _db.transaction(() async {
      await _acknowledgeOutbox(message);
      return await _messages.upsert(message);
    });
  }

  @override
  Future<void> recordHistoryBatch(List<IncomingChatMessage> messages) async {
    if (messages.isEmpty) {
      return;
    }
    await _db.transaction(() => _recordHistory(messages));
  }

  Future<void> _recordHistory(List<IncomingChatMessage> messages) async {
    for (final message in messages) {
      await _acknowledgeOutbox(message);
    }
    await _messages.upsertAll(messages);
  }

  @override
  Future<void> reconcileHistoryPage({
    required String conversationId,
    required int? beforeServerMessageId,
    required List<IncomingChatMessage> messages,
    required bool hasMore,
    Set<int> liveServerIds = const {},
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
        freshServerIds: freshServerIds..addAll(liveServerIds),
        hasMore: hasMore,
      );
      await _recordHistory(
        liveServerIds.isEmpty
            ? messages
            : [
                for (final message in messages)
                  if (!liveServerIds.contains(message.serverMessageId)) message,
              ],
      );
      await _messages.recalculateConversationSummary(validatedId);
    });
  }

  Future<void> _acknowledgeOutbox(IncomingChatMessage message) async {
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
    final clientMessageId = message.clientMessageId;
    if (clientMessageId != null) {
      await _outbox.remove(clientMessageId);
    }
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
  Future<ConversationSyncResult> reconcileSyncedConversations(
    List<ChatConversationSummary> summaries, {
    String? nextCursor,
    Set<String>? deletedConversationIds,
    Set<String> updatedDuringSync = const {},
    Set<String> emojiUpdatesDuringSync = const {},
    Map<String, int> readsDuringSync = const {},
  }) {
    return _db.transaction(() async {
      final conversations = _db.conversationsTable;
      final messages = _db.messagesTable;
      final outbox = _db.outboxMessagesTable;
      final cachedId = subqueryExpression<int>(
        _db.selectOnly(messages)
          ..addColumns([messages.serverMessageId.max()])
          ..where(messages.conversationId.equalsExp(conversations.id)),
      );
      final pending = existsQuery(
        _db.select(outbox)
          ..where((row) => row.conversationId.equalsExp(conversations.id)),
      );
      final query = _db.select(conversations).addColumns([cachedId, pending]);
      if (deletedConversationIds != null) {
        final affected = summaries
            .map((summary) => summary.conversationId)
            .followedBy(deletedConversationIds)
            .followedBy(readsDuringSync.keys);
        final latest = conversations.latestMessageId;
        query.where(
          conversations.id.isIn(affected) |
              conversations.lastReadMessageId.isNotNull() |
              coalesce([cachedId, latest]).isNotExp(latest),
        );
      }
      final existing = {
        for (final row in await query.get())
          row.readTable(conversations).id: row,
      };
      final changes = <ConversationsTableCompanion>[];
      final history = <HistorySync>[];
      final pendingReads = <String, int>{};
      final readPositions = <String, int>{};

      void merge(
        String id,
        TypedResult? row,
        ChatConversationSummary? summary,
      ) {
        final previous = row?.readTable(conversations);
        final updated = updatedDuringSync.contains(id);
        if (updated && previous == null) return;
        final local = previous?.lastReadMessageId;
        final remote = _furthestRead(
          readsDuringSync[id],
          summary == null
              ? previous?.remoteReadMessageId
              : summary.lastReadMessageId,
        );
        final read = _furthestRead(local, remote);
        if (read != null) {
          readPositions[id] = read;
          if (read != remote) pendingReads[id] = read;
        }
        final cached = updated ? null : row?.read(cachedId);
        final latest = summary == null
            ? previous?.latestMessageId
            : summary.latestMessageId;
        if (cached != null && cached != latest) {
          history.add((conversationId: id, cachedId: cached, serverId: latest));
        }
        final emoji = updated || emojiUpdatesDuringSync.contains(id)
            ? previous?.emoji ?? summary?.emoji
            : summary?.emoji ?? previous?.emoji;
        if (summary == null || updated) {
          final current = previous!;
          if (read == local &&
              remote == current.remoteReadMessageId &&
              emoji == current.emoji) {
            return;
          }
          changes.add(
            current
                .copyWith(
                  emoji: Value(emoji),
                  lastReadMessageId: Value(read),
                  remoteReadMessageId: Value(remote),
                )
                .toCompanion(false),
          );
          return;
        }
        final next = _syncedConversation(
          summary: summary,
          existing: previous,
          emoji: emoji,
          lastReadMessageId: read,
          remoteReadMessageId: remote,
          hasPendingOutbox: row?.read(pending) ?? false,
        );
        if (next != previous) changes.add(next.toCompanion(false));
      }

      for (final summary in summaries) {
        final id = summary.conversationId;
        merge(id, existing.remove(id), summary);
      }

      final deletedIds = <String>{};
      for (final entry in existing.entries) {
        final id = entry.key;
        if (deletedConversationIds != null &&
            !deletedConversationIds.contains(id)) {
          merge(id, entry.value, null);
          continue;
        }
        if (updatedDuringSync.contains(id) ||
            emojiUpdatesDuringSync.contains(id) ||
            entry.value.read(pending)!) {
          continue;
        }
        await _inbox.unlinkConversation(id);
        await (_db.delete(
          conversations,
        )..where((row) => row.id.equals(id))).go();
        deletedIds.add(id);
      }
      if (changes.isNotEmpty) {
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(conversations, changes);
        });
      }
      await _savePosition(conversationCursor: Value(nextCursor));
      return (
        deletedIds: deletedIds,
        history: history,
        pendingReads: pendingReads,
        readPositions: readPositions,
      );
    });
  }

  int? _furthestRead(int? first, int? second) {
    if (first == null) return second;
    if (second == null) return first;
    return math.max(first, second);
  }

  ConversationRow _syncedConversation({
    required ChatConversationSummary summary,
    required ConversationRow? existing,
    required String? emoji,
    required int? lastReadMessageId,
    required int? remoteReadMessageId,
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
    return ConversationRow(
      id: summary.conversationId,
      title: summary.title,
      emoji: emoji,
      latestMessageId: summary.latestMessageId,
      lastReadMessageId: lastReadMessageId,
      remoteReadMessageId: remoteReadMessageId,
      latestMessagePreview: preview,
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
                emoji: Value(event.emoji),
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
      if ((event.title ?? existing.title) == existing.title &&
          (event.emoji ?? existing.emoji) == existing.emoji &&
          (event.latestMessageId ?? existing.latestMessageId) ==
              existing.latestMessageId &&
          (nextUpdatedAtMs ?? existing.updatedAtMs) == existing.updatedAtMs) {
        return;
      }
      await (_db.update(
        _db.conversationsTable,
      )..where((table) => table.id.equals(event.conversationId))).write(
        ConversationsTableCompanion(
          title: Value.absentIfNull(event.title),
          emoji: Value.absentIfNull(event.emoji),
          latestMessageId: Value.absentIfNull(event.latestMessageId),
          updatedAtMs: Value.absentIfNull(nextUpdatedAtMs),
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
