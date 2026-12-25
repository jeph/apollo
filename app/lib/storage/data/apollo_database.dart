import 'package:apollo/storage/data/apollo_tables.dart';
import 'package:apollo/storage/data/storage_constants.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'apollo_database.g.dart';

@DriftDatabase(
  tables: [
    ConversationsTable,
    MessagesTable,
    ActivityStepsTable,
    OutboxMessagesTable,
    OutboxAttachmentsTable,
    InboxCardsTable,
    InboxReadStateTable,
    SyncPositionTable,
  ],
)
class ApolloDatabase extends _$ApolloDatabase {
  new(super.e);

  factory open({
    String name = defaultDatabaseName,
    Future<Object> Function()? databaseDirectory,
  }) {
    return ApolloDatabase(
      driftDatabase(
        name: name,
        native: DriftNativeOptions(databaseDirectory: databaseDirectory),
      ),
    );
  }

  @override
  int get schemaVersion => 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: destructiveFallback.onUpgrade,
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA synchronous = NORMAL');
    },
  );

  Future<void> clearCache() => transaction(_clearCache);

  Future<void> _clearCache() async {
    await delete(activityStepsTable).go();
    await delete(messagesTable).go();
    await delete(conversationsTable).go();
    await delete(inboxCardsTable).go();
    await delete(syncPositionTable).go();
  }

  Future<void> clearAll() {
    return transaction(() async {
      await _clearCache();
      await delete(inboxReadStateTable).go();
      await delete(outboxMessagesTable).go();
    });
  }
}
