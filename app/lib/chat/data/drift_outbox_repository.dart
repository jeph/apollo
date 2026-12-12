import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftOutboxRepository implements OutboxRepository {
  const new(this._db);

  final ApolloDatabase _db;

  @override
  Stream<List<OutboxMessage>> watchAll() {
    return _selectOrderedOutbox().watch().map(
      (rows) => rows.map(outboxMessageFromRow).toList(growable: false),
    );
  }

  @override
  Stream<List<OutboxMessage>> watchByConversation(String conversationId) {
    final validatedId = validateConversationId(conversationId);
    final query = _selectOrderedOutbox()
      ..where((table) => table.conversationId.equals(validatedId));
    return query.watch().map(
      (rows) => rows.map(outboxMessageFromRow).toList(growable: false),
    );
  }

  @override
  Future<List<OutboxMessage>> listPending() async {
    final pendingStatus = outboxStatusToStorage(OutboxMessageStatus.pending);
    final table = _db.outboxMessagesTable;
    final unacceptedReplies = _db.selectOnly(table)
      ..addColumns([table.conversationId])
      ..where(
        table.inboxCardId.isNotNull() &
            table.status
                .equals(outboxStatusToStorage(OutboxMessageStatus.sending))
                .not(),
      );
    final query = _selectOrderedOutbox()
      ..where(
        (row) =>
            row.status.equals(pendingStatus) &
            (row.inboxCardId.isNotNull() |
                row.conversationId.isNotInQuery(unacceptedReplies)),
      );
    final rows = await query.get();
    return rows.map(outboxMessageFromRow).toList(growable: false);
  }

  @override
  Future<OutboxMessage?> findByClientMessageId(String clientMessageId) async {
    final validatedId = validateClientMessageId(clientMessageId);
    final row =
        await (_db.select(_db.outboxMessagesTable)
              ..where((table) => table.clientMessageId.equals(validatedId)))
            .getSingleOrNull();
    return row == null ? null : outboxMessageFromRow(row);
  }

  @override
  Future<void> enqueue(OutboxMessage message) async {
    await _db
        .into(_db.outboxMessagesTable)
        .insert(outboxMessageToCompanion(message));
  }

  @override
  Future<void> markSending(
    String clientMessageId, {
    required DateTime updatedAt,
  }) async {
    final validatedId = validateClientMessageId(clientMessageId);
    await (_db.update(
      _db.outboxMessagesTable,
    )..where((table) => table.clientMessageId.equals(validatedId))).write(
      OutboxMessagesTableCompanion.custom(
        status: Variable(outboxStatusToStorage(OutboxMessageStatus.sending)),
        errorMessage: const Constant(null),
        attemptCount: _db.outboxMessagesTable.attemptCount + const Constant(1),
        updatedAtMs: Variable(toUtcEpochMs(updatedAt)),
      ),
    );
  }

  @override
  Future<void> markPending(
    String clientMessageId, {
    required DateTime updatedAt,
  }) async {
    final validatedId = validateClientMessageId(clientMessageId);
    await (_db.update(
      _db.outboxMessagesTable,
    )..where((table) => table.clientMessageId.equals(validatedId))).write(
      OutboxMessagesTableCompanion(
        status: Value(outboxStatusToStorage(OutboxMessageStatus.pending)),
        errorMessage: const Value(null),
        updatedAtMs: Value(toUtcEpochMs(updatedAt)),
      ),
    );
  }

  @override
  Future<void> markFailed(
    String clientMessageId, {
    required String errorMessage,
    required DateTime updatedAt,
  }) async {
    final validatedId = validateClientMessageId(clientMessageId);
    await (_db.update(
      _db.outboxMessagesTable,
    )..where((table) => table.clientMessageId.equals(validatedId))).write(
      OutboxMessagesTableCompanion(
        status: Value(outboxStatusToStorage(OutboxMessageStatus.failed)),
        errorMessage: Value(errorMessage),
        updatedAtMs: Value(toUtcEpochMs(updatedAt)),
      ),
    );
  }

  @override
  Future<int> resetInFlightToPending({required DateTime updatedAt}) {
    final sendingStatus = outboxStatusToStorage(OutboxMessageStatus.sending);
    final pendingStatus = outboxStatusToStorage(OutboxMessageStatus.pending);
    return (_db.update(
      _db.outboxMessagesTable,
    )..where((table) => table.status.equals(sendingStatus))).write(
      OutboxMessagesTableCompanion(
        status: Value(pendingStatus),
        updatedAtMs: Value(toUtcEpochMs(updatedAt)),
      ),
    );
  }

  @override
  Future<void> remove(String clientMessageId) async {
    final validatedId = validateClientMessageId(clientMessageId);
    await (_db.delete(
      _db.outboxMessagesTable,
    )..where((table) => table.clientMessageId.equals(validatedId))).go();
  }

  @override
  Future<void> deleteByConversation(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    await (_db.delete(
      _db.outboxMessagesTable,
    )..where((table) => table.conversationId.equals(validatedId))).go();
  }

  SimpleSelectStatement<$OutboxMessagesTableTable, OutboxMessageRow>
  _selectOrderedOutbox() {
    return _db.select(_db.outboxMessagesTable)..orderBy([
      (table) => OrderingTerm.asc(table.createdAtMs),
      (table) => OrderingTerm.asc(table.clientMessageId),
    ]);
  }
}
