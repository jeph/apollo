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
  ],
)
class ApolloDatabase extends _$ApolloDatabase {
  new(super.e);

  factory open({String name = defaultDatabaseName}) {
    return ApolloDatabase(driftDatabase(name: name));
  }

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> clearCache() {
    return transaction(() async {
      await delete(activityStepsTable).go();
      await delete(messagesTable).go();
      await delete(conversationsTable).go();
    });
  }

  Future<void> clearAll() {
    return transaction(() async {
      await delete(activityStepsTable).go();
      await delete(messagesTable).go();
      await delete(conversationsTable).go();
      await delete(outboxMessagesTable).go();
    });
  }
}
