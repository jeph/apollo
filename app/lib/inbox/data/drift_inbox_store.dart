import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftInboxStore {
  const new(this._db);

  final ApolloDatabase _db;

  Stream<List<InboxCard>> watchInbox() {
    final query = _db.select(_db.inboxCardsTable)
      ..orderBy([
        (table) => OrderingTerm.asc(table.createdAtMs),
        (table) => OrderingTerm.asc(table.cardId),
      ]);
    return query
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              InboxCard(
                cardId: row.cardId,
                title: row.title,
                content: row.content,
                createdAt: fromUtcEpochMs(row.createdAtMs),
                isRead: row.isRead,
                conversationId: row.conversationId,
              ),
          ],
        )
        .distinct(listsEqual);
  }

  Future<void> upsertInboxCards(List<InboxCard> cards) async {
    if (cards.isEmpty) {
      return;
    }
    await _db.transaction(() async {
      final readThrough = (await _readState())?.throughId ?? 0;
      final pendingReplies = await _pendingReplies();
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(_db.inboxCardsTable, [
          for (final card in cards)
            InboxCardsTableCompanion.insert(
              cardId: Value(card.cardId),
              title: Value(card.title),
              content: card.content,
              createdAtMs: toUtcEpochMs(card.createdAt),
              isRead: Value(card.isRead || card.cardId <= readThrough),
              conversationId: Value(
                card.conversationId ?? pendingReplies[card.cardId],
              ),
            ),
        ]);
      });
    });
  }

  Future<Map<int, String>> _pendingReplies() async {
    final outbox = _db.outboxMessagesTable;
    final query = _db.selectOnly(outbox)
      ..addColumns([outbox.inboxCardId, outbox.conversationId])
      ..where(outbox.inboxCardId.isNotNull());
    return {
      for (final row in await query.get())
        row.read(outbox.inboxCardId)!: row.read(outbox.conversationId)!,
    };
  }

  Future<void> linkReply(int cardId, String conversationId) async {
    final update = _db.update(_db.inboxCardsTable)
      ..where(
        (table) => table.cardId.equals(cardId) & table.conversationId.isNull(),
      );
    final linked = await update.write(
      InboxCardsTableCompanion(conversationId: Value(conversationId)),
    );
    if (linked == 0) {
      throw const InboxReplyUnavailableException();
    }
  }

  Future<void> unlinkConversation(String conversationId) async {
    await (_db.update(_db.inboxCardsTable)
          ..where((table) => table.conversationId.equals(conversationId)))
        .write(const InboxCardsTableCompanion(conversationId: Value(null)));
  }

  Future<InboxReadStateRow?> _readState() =>
      _db.select(_db.inboxReadStateTable).getSingleOrNull();

  Future<void> markInboxRead(int throughId) {
    return _db.transaction(() async {
      final readThrough = (await _readState())?.throughId ?? 0;
      if (throughId <= readThrough) {
        return;
      }
      await _db
          .into(_db.inboxReadStateTable)
          .insertOnConflictUpdate(
            InboxReadStateRow(id: 1, throughId: throughId, pending: true),
          );
      await (_db.update(_db.inboxCardsTable)..where(
            (table) =>
                table.cardId.isSmallerOrEqualValue(throughId) &
                table.isRead.not(),
          ))
          .write(const InboxCardsTableCompanion(isRead: Value(true)));
    });
  }

  Future<int?> readThrough() async {
    final cards = _db.inboxCardsTable;
    final firstUnread = subqueryExpression<int>(
      _db.selectOnly(cards)
        ..addColumns([cards.cardId.min()])
        ..where(cards.isRead.not()),
    );
    final lastRead = cards.cardId.max();
    final query = _db.selectOnly(cards)
      ..addColumns([lastRead])
      ..where(
        cards.isRead &
            (firstUnread.isNull() | cards.cardId.isSmallerThan(firstUnread)),
      );
    return (await query.getSingle()).read(lastRead);
  }

  Future<int?> pendingInboxRead() async {
    final state = await _readState();
    return state != null && state.pending ? state.throughId : null;
  }

  Future<void> confirmInboxRead(int throughId) async {
    await (_db.update(_db.inboxReadStateTable)
          ..where((table) => table.throughId.isSmallerOrEqualValue(throughId)))
        .write(const InboxReadStateTableCompanion(pending: Value(false)));
  }
}
