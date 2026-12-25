import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';

abstract interface class ConversationRepository {
  Stream<List<Conversation>> watchAll();

  Stream<Conversation?> watchById(String conversationId);

  Future<Conversation?> findById(String conversationId);

  Future<List<Conversation>> listAll();

  Future<void> upsert(Conversation conversation);

  Future<void> upsertAll(List<Conversation> conversations);

  Future<void> updateTitle(
    String conversationId, {
    required String? title,
    DateTime? updatedAt,
  });

  Future<void> markRead(
    String conversationId, {
    required int lastReadMessageId,
  });

  Future<void> deleteById(String conversationId);
}

typedef SavedHistoryPage = ({int oldestServerMessageId, String fingerprint});

abstract interface class MessageRepository {
  Stream<MessageWindow> watchByConversation(
    String conversationId, {
    required int limit,
    ChatMessage? reachingBackTo,
  });

  Future<List<ChatMessage>> listByConversation(String conversationId);

  Future<List<ChatMessage>> listPage(
    String conversationId, {
    int? beforeServerMessageId,
    int? afterServerMessageId,
    int limit = defaultMessagePageSize,
  });

  /// Reads and hashes the page away from the caller's isolate. Null when no
  /// message is saved there.
  Future<SavedHistoryPage?> describePage(
    String conversationId, {
    required int limit,
    int? beforeServerMessageId,
  });

  /// The steps behind [ChatMessage.storedActivity].
  Future<List<ActivityStep>> listSteps(int messageLocalId);

  Future<List<MessageMatch>> search(String query);

  Future<ChatMessage> upsert(IncomingChatMessage message);

  Future<void> upsertAll(List<IncomingChatMessage> messages);

  Future<void> replaceServerRange({
    required String conversationId,
    required int minServerMessageId,
    required int maxServerMessageId,
    required List<IncomingChatMessage> replacement,
  });

  Future<void> deleteAfterServerMessageId(
    String conversationId, {
    required int serverMessageId,
  });
}

abstract interface class OutboxRepository {
  Stream<List<OutboxMessage>> watchAll();

  Stream<List<OutboxMessage>> watchByConversation(String conversationId);

  Future<List<OutboxMessage>> listPending();

  Future<OutboxMessage?> findByClientMessageId(String clientMessageId);

  Future<void> enqueue(OutboxMessage message);

  /// Returns false when the message isn't waiting to be sent anymore.
  Future<bool> markSending(
    String clientMessageId, {
    required DateTime updatedAt,
  });

  Future<void> markPending(
    String clientMessageId, {
    required DateTime updatedAt,
  });

  Future<void> markFailed(
    String clientMessageId, {
    required String errorMessage,
    required DateTime updatedAt,
  });

  /// Fails a message that isn't on its way yet. Returns false for any other.
  Future<bool> cancelPending(
    String clientMessageId, {
    required String errorMessage,
    required DateTime updatedAt,
  });

  Future<int> resetInFlightToPending({required DateTime updatedAt});

  Future<void> remove(String clientMessageId);

  Future<void> deleteByConversation(String conversationId);
}

typedef HistorySync = ({String conversationId, int cachedId, int? serverId});

typedef ConversationSyncResult = ({
  Set<String> deletedIds,
  List<HistorySync> history,
  Map<String, int> pendingReads,
  Map<String, int> readPositions,
});

abstract interface class ChatLocalStore {
  Future<({String? conversationCursor, int inboxRevision})> syncPosition();

  Stream<List<InboxCard>> watchInbox();

  Future<void> upsertInboxCards(List<InboxCard> cards);

  Future<void> applyInboxPage(List<InboxCard> cards, {required int revision});

  Future<void> markInboxRead(int throughId);

  Future<int?> inboxReadThrough();

  Future<int?> pendingInboxRead();

  Future<void> confirmInboxRead(int throughId);

  Future<ChatMessage> recordServerMessage(IncomingChatMessage message);

  Future<void> recordHistoryBatch(List<IncomingChatMessage> messages);

  Future<void> reconcileHistoryPage({
    required String conversationId,
    required int? beforeServerMessageId,
    required List<IncomingChatMessage> messages,
    required bool hasMore,
    Set<int> liveServerIds = const {},
  });

  Future<void> enqueueLocalMessage({
    required OutboxMessage outboxMessage,
    required DateTime conversationCreatedAt,
  });

  Future<ConversationSyncResult> reconcileSyncedConversations(
    List<ChatConversationSummary> summaries, {
    String? nextCursor,
    Set<String>? deletedConversationIds,
    Set<String> updatedDuringSync = const {},
    Set<String> emojiUpdatesDuringSync = const {},
    Map<String, int> readsDuringSync = const {},
  });

  Future<void> applyConversationEvent(ChatConversationEvent event);

  Future<void> deleteConversation(String conversationId);

  Future<void> clearCache();

  Future<void> clearAll();
}
