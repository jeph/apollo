import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class DriftOutboxRepository implements OutboxRepository {
  const new(this._db);

  final ApolloDatabase _db;

  @override
  Stream<List<OutboxMessage>> watchAll() {
    return _watch(_selectOrderedOutbox());
  }

  @override
  Stream<List<OutboxMessage>> watchByConversation(String conversationId) {
    final validatedId = validateConversationId(conversationId);
    final query = _selectOrderedOutbox()
      ..where((table) => table.conversationId.equals(validatedId));
    return _watch(query);
  }

  Stream<List<OutboxMessage>> _watch(
    SimpleSelectStatement<$OutboxMessagesTableTable, OutboxMessageRow> query,
  ) {
    final files = <String, List<OutgoingAttachment>>{};
    return query
        .watch()
        .asyncMap((rows) => _hydrate(rows, files))
        .distinct(listsEqual);
  }

  Future<List<OutboxMessage>> _hydrate(
    List<OutboxMessageRow> rows,
    Map<String, List<OutgoingAttachment>> files,
  ) async {
    final ids = {
      for (final row in rows)
        if (row.hasAttachments) row.clientMessageId,
    };
    files.removeWhere((id, _) => !ids.contains(id));
    ids.removeAll(files.keys);
    if (ids.isNotEmpty) {
      final uploads =
          await (_db.select(_db.outboxAttachmentsTable)
                ..where((table) => table.clientMessageId.isIn(ids))
                ..orderBy([(table) => OrderingTerm.asc(table.position)]))
              .get();
      for (final upload in uploads) {
        (files[upload.clientMessageId] ??= []).add(
          OutgoingAttachment(
            name: upload.name,
            mimeType: upload.mimeType,
            inlineImage: upload.inlineImage,
            bytes: upload.bytes,
          ),
        );
      }
    }
    return [
      for (final row in rows)
        if (!row.hasAttachments || files.containsKey(row.clientMessageId))
          outboxMessageFromRow(row, files[row.clientMessageId] ?? const []),
    ];
  }

  @override
  Future<List<OutboxMessage>> listNextPending({
    Set<String> busyConversations = const {},
    bool canUpload = true,
  }) async {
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
    final claimed = {...busyConversations};
    var isUploadFree = canUpload;
    final next = <OutboxMessageRow>[];
    for (final row in await query.get()) {
      if (!claimed.add(row.conversationId)) continue;
      if (row.hasAttachments) {
        if (!isUploadFree) continue;
        isUploadFree = false;
      }
      next.add(row);
    }
    return await _hydrate(next, {});
  }

  @override
  Future<OutboxMessage?> findByClientMessageId(String clientMessageId) async {
    final row =
        await (_db.select(_db.outboxMessagesTable)
              ..where((table) => table.clientMessageId.equals(clientMessageId)))
            .getSingleOrNull();
    if (row == null) return null;
    return (await _hydrate([row], {})).singleOrNull;
  }

  @override
  Future<void> enqueue(OutboxMessage message) async {
    await _db.batch((batch) {
      batch.insert(_db.outboxMessagesTable, outboxMessageToCompanion(message));
      for (final (position, file) in message.attachments.indexed) {
        batch.insert(
          _db.outboxAttachmentsTable,
          OutboxAttachmentsTableCompanion.insert(
            clientMessageId: message.clientMessageId,
            position: position,
            name: file.name,
            mimeType: file.mimeType,
            inlineImage: file.inlineImage,
            bytes: file.bytes,
          ),
        );
      }
    });
  }

  @override
  Future<bool> markSending(
    String clientMessageId, {
    required DateTime updatedAt,
  }) async {
    final changed = await _updatePending(clientMessageId).write(
      OutboxMessagesTableCompanion.custom(
        status: Variable(outboxStatusToStorage(OutboxMessageStatus.sending)),
        errorMessage: const Constant(null),
        attemptCount: _db.outboxMessagesTable.attemptCount + const Constant(1),
        updatedAtMs: Variable(toUtcEpochMs(updatedAt)),
      ),
    );
    return changed > 0;
  }

  UpdateStatement<$OutboxMessagesTableTable, OutboxMessageRow> _updatePending(
    String clientMessageId,
  ) {
    final pendingStatus = outboxStatusToStorage(OutboxMessageStatus.pending);
    return _db.update(_db.outboxMessagesTable)..where(
      (table) =>
          table.clientMessageId.equals(clientMessageId) &
          table.status.equals(pendingStatus),
    );
  }

  @override
  Future<void> markPending(
    String clientMessageId, {
    required DateTime updatedAt,
  }) async {
    await (_db.update(
      _db.outboxMessagesTable,
    )..where((table) => table.clientMessageId.equals(clientMessageId))).write(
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
    await (_db.update(_db.outboxMessagesTable)
          ..where((table) => table.clientMessageId.equals(clientMessageId)))
        .write(_failed(errorMessage, updatedAt));
  }

  @override
  Future<bool> cancelPending(
    String clientMessageId, {
    required String errorMessage,
    required DateTime updatedAt,
  }) async {
    final changed = await _updatePending(clientMessageId)
        .write(_failed(errorMessage, updatedAt));
    return changed > 0;
  }

  OutboxMessagesTableCompanion _failed(
    String errorMessage,
    DateTime updatedAt,
  ) => OutboxMessagesTableCompanion(
    status: Value(outboxStatusToStorage(OutboxMessageStatus.failed)),
    errorMessage: Value(errorMessage),
    updatedAtMs: Value(toUtcEpochMs(updatedAt)),
  );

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
    await (_db.delete(
      _db.outboxMessagesTable,
    )..where((table) => table.clientMessageId.equals(clientMessageId))).go();
  }

  @override
  Future<void> deleteByConversation(String conversationId) async {
    await (_db.delete(
      _db.outboxMessagesTable,
    )..where((table) => table.conversationId.equals(conversationId))).go();
  }

  SimpleSelectStatement<$OutboxMessagesTableTable, OutboxMessageRow>
  _selectOrderedOutbox() {
    return _db.select(_db.outboxMessagesTable)..orderBy([
      (table) => OrderingTerm.asc(table.createdAtMs),
      (table) => OrderingTerm.asc(table.clientMessageId),
    ]);
  }
}
