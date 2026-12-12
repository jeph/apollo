import 'package:apollo/chat/data/drift_conversation_summary.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/storage/data/apollo_database.dart';

final class DriftChatLocalStore implements ChatLocalStore {
  new(
    this._db, {
    DriftMessageRepository? messages,
    DriftOutboxRepository? outbox,
  }) : _messages = messages ?? DriftMessageRepository(_db),
       _outbox = outbox ?? DriftOutboxRepository(_db);

  final ApolloDatabase _db;
  final DriftMessageRepository _messages;
  final DriftOutboxRepository _outbox;

  @override
  Future<ChatMessage> recordServerMessage(IncomingChatMessage message) {
    return _db.transaction(() async {
      final stored = await _messages.upsert(message);
      final clientMessageId = message.clientMessageId;
      if (clientMessageId != null) {
        await _outbox.remove(clientMessageId);
      }
      return stored;
    });
  }

  @override
  Future<void> enqueueLocalMessage({
    required OutboxMessage outboxMessage,
    required DateTime conversationCreatedAt,
  }) {
    return _db.transaction(() async {
      await _outbox.enqueue(outboxMessage);
      await syncConversationActivity(
        _db,
        conversationId: outboxMessage.conversationId,
        content: outboxMessage.text,
        activityAt: outboxMessage.createdAt,
        conversationCreatedAt: conversationCreatedAt,
      );
    });
  }

  @override
  Future<void> clearCache() => _db.clearCache();

  @override
  Future<void> clearAll() => _db.clearAll();
}
