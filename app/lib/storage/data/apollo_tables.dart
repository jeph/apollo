import 'package:drift/drift.dart';

@DataClassName('ConversationRow')
@TableIndex(name: 'idx_conversations_updated_at', columns: {#updatedAtMs})
class ConversationsTable extends Table {
  @override
  String get tableName => 'conversations';

  TextColumn get id => text()();

  TextColumn get title => text().nullable()();

  IntColumn get latestMessageId => integer().nullable()();

  IntColumn get lastReadMessageId => integer().nullable()();

  TextColumn get latestMessagePreview => text().nullable()();

  IntColumn get createdAtMs => integer()();

  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('MessageRow')
@TableIndex(
  name: 'idx_messages_conversation_order',
  columns: {#conversationId, #serverMessageId, #createdAtMs, #localId},
)
class MessagesTable extends Table {
  @override
  String get tableName => 'messages';

  IntColumn get localId => integer().autoIncrement()();

  TextColumn get conversationId =>
      text().references(ConversationsTable, #id, onDelete: KeyAction.cascade)();

  IntColumn get serverMessageId => integer().nullable()();

  TextColumn get clientMessageId => text().nullable()();

  TextColumn get role => text()();

  TextColumn get content => text()();

  IntColumn get createdAtMs => integer()();

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {conversationId, serverMessageId},
    {clientMessageId},
  ];
}

@DataClassName('OutboxMessageRow')
@TableIndex(
  name: 'idx_outbox_conversation_created',
  columns: {#conversationId, #createdAtMs},
)
@TableIndex(name: 'idx_outbox_status_created', columns: {#status, #createdAtMs})
class OutboxMessagesTable extends Table {
  @override
  String get tableName => 'outbox_messages';

  TextColumn get clientMessageId => text()();

  TextColumn get conversationId => text()();

  TextColumn get content => text()();

  TextColumn get status => text()();

  TextColumn get errorMessage => text().nullable()();

  IntColumn get attemptCount => integer().withDefault(const Constant(0))();

  IntColumn get createdAtMs => integer()();

  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {clientMessageId};
}
