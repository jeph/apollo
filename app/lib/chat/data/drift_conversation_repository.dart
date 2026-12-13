import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftConversationRepository implements ConversationRepository {
  const new(this._db);

  final ApolloDatabase _db;

  @override
  Stream<List<Conversation>> watchAll() {
    return _selectOrderedConversations()
        .watch()
        .map((rows) => rows.map(conversationFromRow).toList(growable: false))
        .distinct(listsEqual);
  }

  @override
  Stream<Conversation?> watchById(String conversationId) {
    final validatedId = validateConversationId(conversationId);
    final query = _db.select(_db.conversationsTable)
      ..where((table) => table.id.equals(validatedId));
    return query
        .watchSingleOrNull()
        .map((row) => row == null ? null : conversationFromRow(row))
        .distinct();
  }

  @override
  Future<Conversation?> findById(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    final query = _db.select(_db.conversationsTable)
      ..where((table) => table.id.equals(validatedId));
    final row = await query.getSingleOrNull();
    return row == null ? null : conversationFromRow(row);
  }

  @override
  Future<List<Conversation>> listAll() async {
    final rows = await _selectOrderedConversations().get();
    return rows.map(conversationFromRow).toList(growable: false);
  }

  @override
  Future<void> upsert(Conversation conversation) async {
    await _db
        .into(_db.conversationsTable)
        .insertOnConflictUpdate(conversationToCompanion(conversation));
  }

  @override
  Future<void> upsertAll(List<Conversation> conversations) async {
    if (conversations.isEmpty) {
      return;
    }
    await _db.batch((batch) {
      batch.insertAllOnConflictUpdate(
        _db.conversationsTable,
        conversations.map(conversationToCompanion),
      );
    });
  }

  @override
  Future<void> updateTitle(
    String conversationId, {
    required String? title,
    DateTime? updatedAt,
  }) async {
    final validatedId = validateConversationId(conversationId);
    final companion = ConversationsTableCompanion(
      title: Value(title),
      updatedAtMs: updatedAt == null
          ? const Value.absent()
          : Value(toUtcEpochMs(updatedAt)),
    );
    await (_db.update(
      _db.conversationsTable,
    )..where((table) => table.id.equals(validatedId))).write(companion);
  }

  @override
  Future<void> markRead(
    String conversationId, {
    required int lastReadMessageId,
  }) async {
    final validatedId = validateConversationId(conversationId);
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.conversationsTable,
      )..where((table) => table.id.equals(validatedId))).getSingleOrNull();
      if (existing == null) {
        return;
      }
      final currentReadId = existing.lastReadMessageId;
      if (currentReadId != null && currentReadId >= lastReadMessageId) {
        return;
      }
      await (_db.update(
        _db.conversationsTable,
      )..where((table) => table.id.equals(validatedId))).write(
        ConversationsTableCompanion(
          lastReadMessageId: Value(lastReadMessageId),
        ),
      );
    });
  }

  @override
  Future<void> deleteById(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    await (_db.delete(
      _db.conversationsTable,
    )..where((table) => table.id.equals(validatedId))).go();
  }

  SimpleSelectStatement<$ConversationsTableTable, ConversationRow>
  _selectOrderedConversations() {
    return _db.select(_db.conversationsTable)..orderBy([
      (table) => OrderingTerm.desc(table.updatedAtMs),
      (table) => OrderingTerm.asc(table.id),
    ]);
  }
}
