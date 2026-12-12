import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

const _roleUser = 'user';
const _roleAssistant = 'assistant';

const _outboxStatusPending = 'pending';
const _outboxStatusSending = 'sending';
const _outboxStatusFailed = 'failed';

String chatMessageRoleToStorage(ChatMessageRole role) {
  return switch (role) {
    ChatMessageRole.user => _roleUser,
    ChatMessageRole.assistant => _roleAssistant,
  };
}

ChatMessageRole chatMessageRoleFromStorage(String raw) {
  return switch (raw) {
    _roleUser => ChatMessageRole.user,
    _roleAssistant => ChatMessageRole.assistant,
    _ => throw FormatException('Unknown stored chat message role: $raw'),
  };
}

String outboxStatusToStorage(OutboxMessageStatus status) {
  return switch (status) {
    OutboxMessageStatus.pending => _outboxStatusPending,
    OutboxMessageStatus.sending => _outboxStatusSending,
    OutboxMessageStatus.failed => _outboxStatusFailed,
  };
}

OutboxMessageStatus outboxStatusFromStorage(String raw) {
  return switch (raw) {
    _outboxStatusPending => OutboxMessageStatus.pending,
    _outboxStatusSending => OutboxMessageStatus.sending,
    _outboxStatusFailed => OutboxMessageStatus.failed,
    _ => throw FormatException('Unknown stored outbox status: $raw'),
  };
}

int toUtcEpochMs(DateTime timestamp) =>
    timestamp.toUtc().millisecondsSinceEpoch;

DateTime fromUtcEpochMs(int epochMs) =>
    DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true);

Conversation conversationFromRow(ConversationRow row) {
  return Conversation(
    id: row.id,
    title: row.title,
    latestMessageId: row.latestMessageId,
    lastReadMessageId: row.lastReadMessageId,
    latestMessagePreview: row.latestMessagePreview,
    createdAt: fromUtcEpochMs(row.createdAtMs),
    updatedAt: fromUtcEpochMs(row.updatedAtMs),
  );
}

ConversationsTableCompanion conversationToCompanion(Conversation conversation) {
  return ConversationsTableCompanion.insert(
    id: conversation.id,
    title: Value(conversation.title),
    latestMessageId: Value(conversation.latestMessageId),
    lastReadMessageId: Value(conversation.lastReadMessageId),
    latestMessagePreview: Value(conversation.latestMessagePreview),
    createdAtMs: toUtcEpochMs(conversation.createdAt),
    updatedAtMs: toUtcEpochMs(conversation.updatedAt),
  );
}

ChatMessage chatMessageFromRow(MessageRow row) {
  return ChatMessage(
    localId: row.localId,
    conversationId: row.conversationId,
    serverMessageId: row.serverMessageId,
    clientMessageId: row.clientMessageId,
    role: chatMessageRoleFromStorage(row.role),
    content: row.content,
    createdAt: fromUtcEpochMs(row.createdAtMs),
  );
}

OutboxMessage outboxMessageFromRow(OutboxMessageRow row) {
  return OutboxMessage(
    clientMessageId: row.clientMessageId,
    conversationId: row.conversationId,
    text: row.content,
    status: outboxStatusFromStorage(row.status),
    attemptCount: row.attemptCount,
    errorMessage: row.errorMessage,
    createdAt: fromUtcEpochMs(row.createdAtMs),
    updatedAt: fromUtcEpochMs(row.updatedAtMs),
  );
}

OutboxMessagesTableCompanion outboxMessageToCompanion(OutboxMessage message) {
  return OutboxMessagesTableCompanion.insert(
    clientMessageId: message.clientMessageId,
    conversationId: message.conversationId,
    content: message.text,
    status: outboxStatusToStorage(message.status),
    errorMessage: Value(message.errorMessage),
    attemptCount: Value(message.attemptCount),
    createdAtMs: toUtcEpochMs(message.createdAt),
    updatedAtMs: toUtcEpochMs(message.updatedAt),
  );
}
