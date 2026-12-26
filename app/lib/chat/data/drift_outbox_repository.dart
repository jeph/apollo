import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

final class const DriftOutboxRepository(final ApolloDatabase _db)
    implements OutboxRepository {
  @override
  Stream<List<OutboxMessage>> watchByConversation(String conversationId) {
    final query = _selectOrderedOutbox()
      ..where((table) => table.conversationId.equals(conversationId));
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
  Stream<bool> watchHasUnsent() {
    final table = _db.outboxMessagesTable;
    final unsent = _db.selectOnly(table)
      ..addColumns([table.clientMessageId])
      ..where(table.status.equals(OutboxMessageStatus.failed.name).not())
      ..limit(1);
    return unsent.watch().map((rows) => rows.isNotEmpty).distinct();
  }

  @override
  Future<List<OutboxMessage>> listNextPending({
    Set<String> busyConversations = const {},
    bool canUpload = true,
  }) async {
    final table = _db.outboxMessagesTable;
    final unacceptedReplies = _db.selectOnly(table)
      ..addColumns([table.conversationId])
      ..where(
        table.inboxCardId.isNotNull() &
            table.status.equals(OutboxMessageStatus.sending.name).not(),
      );
    final query = _selectOrderedOutbox()
      ..where(
        (row) =>
            row.status.equals(OutboxMessageStatus.pending.name) &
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
  Future<bool> markSending(String clientMessageId) async {
    final changed = await _updatePending(clientMessageId).write(
      OutboxMessagesTableCompanion.custom(
        status: Variable(OutboxMessageStatus.sending.name),
        attemptCount: _db.outboxMessagesTable.attemptCount + const Constant(1),
      ),
    );
    return changed > 0;
  }

  UpdateStatement<$OutboxMessagesTableTable, OutboxMessageRow> _updatePending(
    String clientMessageId,
  ) {
    return _db.update(_db.outboxMessagesTable)..where(
      (table) =>
          table.clientMessageId.equals(clientMessageId) &
          table.status.equals(OutboxMessageStatus.pending.name),
    );
  }

  @override
  Future<void> markPending(String clientMessageId) async {
    await (_db.update(_db.outboxMessagesTable)
          ..where((table) => table.clientMessageId.equals(clientMessageId)))
        .write(_withStatus(OutboxMessageStatus.pending));
  }

  @override
  Future<void> markFailed(String clientMessageId) async {
    await (_db.update(_db.outboxMessagesTable)
          ..where((table) => table.clientMessageId.equals(clientMessageId)))
        .write(_withStatus(OutboxMessageStatus.failed));
  }

  @override
  Future<bool> cancelPending(String clientMessageId) async {
    final changed = await _updatePending(clientMessageId)
        .write(_withStatus(OutboxMessageStatus.failed));
    return changed > 0;
  }

  OutboxMessagesTableCompanion _withStatus(OutboxMessageStatus status) =>
      OutboxMessagesTableCompanion(status: Value(status.name));

  @override
  Future<void> resetInFlightToPending() async {
    await (_db.update(_db.outboxMessagesTable)..where(
          (table) => table.status.equals(OutboxMessageStatus.sending.name),
        ))
        .write(_withStatus(OutboxMessageStatus.pending));
  }

  @override
  Future<void> remove(String clientMessageId) async {
    await (_db.delete(
      _db.outboxMessagesTable,
    )..where((table) => table.clientMessageId.equals(clientMessageId))).go();
  }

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
