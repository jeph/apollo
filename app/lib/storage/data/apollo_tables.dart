import 'package:drift/drift.dart';

@DataClassName('ConversationRow')
@TableIndex(name: 'idx_conversations_updated_at', columns: {#updatedAtMs})
class ConversationsTable extends Table {
  @override
  String get tableName => 'conversations';

  TextColumn get id => text()();

  TextColumn get title => text().nullable()();

  TextColumn get emoji => text().nullable()();

  IntColumn get latestMessageId => integer().nullable()();

  IntColumn get lastReadMessageId => integer().nullable()();

  IntColumn get remoteReadMessageId => integer().nullable()();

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

  TextColumn get attachmentsJson => text().nullable()();

  TextColumn get spokenLinesJson => text().nullable()();

  IntColumn get createdAtMs => integer()();

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {conversationId, serverMessageId},
    {clientMessageId},
  ];
}

@DataClassName('ActivityStepRow')
@TableIndex(
  name: 'idx_activity_steps_message_order',
  columns: {#messageLocalId, #stepOrder},
)
class ActivityStepsTable extends Table {
  @override
  String get tableName => 'activity_steps';

  IntColumn get localId => integer().autoIncrement()();

  IntColumn get messageLocalId => integer().references(
    MessagesTable,
    #localId,
    onDelete: KeyAction.cascade,
  )();

  IntColumn get stepOrder => integer()();

  TextColumn get stepId => text()();

  TextColumn get kind => text()();

  TextColumn get status => text()();

  IntColumn get timestampMs => integer()();

  IntColumn get durationMs => integer().nullable()();

  TextColumn get textContent => text().nullable()();

  TextColumn get toolName => text().nullable()();

  TextColumn get arguments => text().nullable()();

  TextColumn get result => text().nullable()();

  TextColumn get error => text().nullable()();

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {messageLocalId, stepId},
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

  IntColumn get inboxCardId => integer().nullable().unique()();

  BoolColumn get canShowScreen =>
      boolean().withDefault(const Constant(false))();

  BoolColumn get canControlPhone =>
      boolean().withDefault(const Constant(false))();

  BoolColumn get fromLive => boolean().withDefault(const Constant(false))();

  TextColumn get callContextJson => text().nullable()();

  TextColumn get spokenLinesJson => text().nullable()();

  TextColumn get content => text()();

  BoolColumn get hasAttachments =>
      boolean().withDefault(const Constant(false))();

  TextColumn get status => text()();

  TextColumn get errorMessage => text().nullable()();

  IntColumn get attemptCount => integer().withDefault(const Constant(0))();

  IntColumn get createdAtMs => integer()();

  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {clientMessageId};
}

@DataClassName('OutboxAttachmentRow')
class OutboxAttachmentsTable extends Table {
  @override
  String get tableName => 'outbox_attachments';

  TextColumn get clientMessageId => text().references(
    OutboxMessagesTable,
    #clientMessageId,
    onDelete: KeyAction.cascade,
  )();

  IntColumn get position => integer()();

  TextColumn get name => text()();

  TextColumn get mimeType => text()();

  BoolColumn get inlineImage => boolean()();

  BlobColumn get bytes => blob()();

  @override
  Set<Column<Object>> get primaryKey => {clientMessageId, position};
}

@DataClassName('InboxCardRow')
class InboxCardsTable extends Table {
  @override
  String get tableName => 'inbox_cards';

  IntColumn get cardId => integer()();

  TextColumn get title => text().nullable()();

  TextColumn get content => text()();

  IntColumn get createdAtMs => integer()();

  BoolColumn get isRead => boolean().withDefault(const Constant(false))();

  TextColumn get conversationId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {cardId};
}

@DataClassName('SyncPositionRow')
class SyncPositionTable extends Table {
  @override
  String get tableName => 'sync_position';

  IntColumn get id => integer()();

  TextColumn get conversationCursor => text().nullable()();

  IntColumn get inboxRevision => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('InboxReadStateRow')
class InboxReadStateTable extends Table {
  @override
  String get tableName => 'inbox_read_state';

  IntColumn get id => integer().withDefault(const Constant(1))();

  IntColumn get throughId => integer()();

  BoolColumn get pending => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
