import 'dart:math' as math;

import 'package:apollo/chat/data/drift_chat_mappers.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

Future<void> syncConversationActivity(
  ApolloDatabase db, {
  required String conversationId,
  required String content,
  required DateTime activityAt,
  DateTime? conversationCreatedAt,
  int? serverMessageId,
}) async {
  final activityMs = toUtcEpochMs(activityAt);
  final createdAtMs = toUtcEpochMs(conversationCreatedAt ?? activityAt);
  final preview = deriveMessagePreview(content);
  final existing = await (db.select(
    db.conversationsTable,
  )..where((table) => table.id.equals(conversationId))).getSingleOrNull();

  if (existing == null) {
    await db
        .into(db.conversationsTable)
        .insert(
          ConversationsTableCompanion.insert(
            id: conversationId,
            latestMessageId: Value(serverMessageId),
            latestMessagePreview: Value(preview),
            createdAtMs: createdAtMs,
            updatedAtMs: activityMs,
          ),
        );
    return;
  }

  final currentLatestId = existing.latestMessageId;
  final advancesServerId =
      serverMessageId != null &&
      (currentLatestId == null || serverMessageId > currentLatestId);
  final updatesCurrentLatest =
      serverMessageId != null && currentLatestId == serverMessageId;
  final newerWithoutServerId =
      serverMessageId == null && activityMs >= existing.updatedAtMs;

  if (!advancesServerId && !updatesCurrentLatest && !newerWithoutServerId) {
    return;
  }

  if (!advancesServerId &&
      existing.latestMessagePreview == preview &&
      existing.updatedAtMs >= activityMs) {
    return;
  }

  await (db.update(
    db.conversationsTable,
  )..where((table) => table.id.equals(existing.id))).write(
    ConversationsTableCompanion(
      latestMessageId: advancesServerId
          ? Value(serverMessageId)
          : const Value.absent(),
      latestMessagePreview: Value(preview),
      updatedAtMs: Value(math.max(existing.updatedAtMs, activityMs)),
    ),
  );
}
