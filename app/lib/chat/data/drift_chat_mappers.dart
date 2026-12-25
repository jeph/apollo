import 'dart:convert';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

const _roleUser = 'user';
const storedAssistantRole = 'assistant';
const _roleSteers = 'user_steers';

const _outboxStatusPending = 'pending';
const _outboxStatusSending = 'sending';
const _outboxStatusFailed = 'failed';

const _stepKindThought = 'thought';
const _stepKindTool = 'tool';

const _stepStatusRunning = 'running';
const _stepStatusCompleted = 'completed';
const _stepStatusFailed = 'failed';

({String role, String content}) messageBodyToStorage(
  IncomingChatMessage message,
) {
  if (message.steeringParts.isNotEmpty) {
    return (role: _roleSteers, content: jsonEncode(message.steeringParts));
  }
  final role = switch (message.role) {
    ChatMessageRole.user => _roleUser,
    ChatMessageRole.assistant => storedAssistantRole,
  };
  return (role: role, content: message.content);
}

ChatMessageRole chatMessageRoleFromStorage(String raw) {
  return switch (raw) {
    _roleUser || _roleSteers => ChatMessageRole.user,
    storedAssistantRole => ChatMessageRole.assistant,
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
    emoji: row.emoji,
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
    emoji: Value.absentIfNull(conversation.emoji),
    latestMessageId: Value(conversation.latestMessageId),
    lastReadMessageId: Value(conversation.lastReadMessageId),
    latestMessagePreview: Value(conversation.latestMessagePreview),
    createdAtMs: toUtcEpochMs(conversation.createdAt),
    updatedAtMs: toUtcEpochMs(conversation.updatedAt),
  );
}

String activityStepKindToStorage(ActivityStepKind kind) {
  return switch (kind) {
    ActivityStepKind.thought => _stepKindThought,
    ActivityStepKind.tool => _stepKindTool,
  };
}

ActivityStepKind activityStepKindFromStorage(String raw) {
  return switch (raw) {
    _stepKindThought => ActivityStepKind.thought,
    _stepKindTool => ActivityStepKind.tool,
    _ => throw FormatException('Unknown stored activity step kind: $raw'),
  };
}

String activityStepStatusToStorage(ActivityStepStatus status) {
  return switch (status) {
    ActivityStepStatus.running => _stepStatusRunning,
    ActivityStepStatus.completed => _stepStatusCompleted,
    ActivityStepStatus.failed => _stepStatusFailed,
  };
}

ActivityStepStatus activityStepStatusFromStorage(String raw) {
  return switch (raw) {
    _stepStatusRunning => ActivityStepStatus.running,
    _stepStatusCompleted => ActivityStepStatus.completed,
    _stepStatusFailed => ActivityStepStatus.failed,
    _ => throw FormatException('Unknown stored activity step status: $raw'),
  };
}

ActivityStep activityStepFromRow(ActivityStepRow row) {
  return ActivityStep(
    stepId: row.stepId,
    kind: activityStepKindFromStorage(row.kind),
    status: activityStepStatusFromStorage(row.status),
    timestamp: fromUtcEpochMs(row.timestampMs),
    durationMs: row.durationMs,
    text: row.textContent,
    toolName: row.toolName,
    arguments: row.arguments,
    result: row.result,
    error: row.error,
  );
}

ActivityStepsTableCompanion activityStepToCompanion({
  required int messageLocalId,
  required int stepOrder,
  required ActivityStep step,
}) {
  return ActivityStepsTableCompanion.insert(
    messageLocalId: messageLocalId,
    stepOrder: stepOrder,
    stepId: step.stepId,
    kind: activityStepKindToStorage(step.kind),
    status: activityStepStatusToStorage(step.status),
    timestampMs: toUtcEpochMs(step.timestamp),
    durationMs: Value(step.durationMs),
    textContent: Value(step.text),
    toolName: Value(step.toolName),
    arguments: Value(step.arguments),
    result: Value(step.result),
    error: Value(step.error),
  );
}

String? encodeMessageAttachments(List<ChatAttachment> attachments) {
  if (attachments.isEmpty) return null;
  return jsonEncode([
    for (final file in attachments)
      {
        'id': file.id,
        'name': file.name,
        'mimeType': file.mimeType,
        'sizeBytes': file.sizeBytes,
        if (file.inlineImage) 'inlineImage': true,
      },
  ]);
}

List<ChatAttachment> decodeMessageAttachments(String? encoded) {
  if (encoded == null) return const [];
  final rows = jsonDecode(encoded) as List<Object?>;
  return rows
      .map((row) {
        final file = row! as Map<String, Object?>;
        return ChatAttachment(
          id: file['id']! as String,
          name: file['name']! as String,
          mimeType: file['mimeType']! as String,
          sizeBytes: file['sizeBytes']! as int,
          inlineImage: file['inlineImage'] as bool? ?? false,
        );
      })
      .toList(growable: false);
}

List<String> steeringPartsFromRow(MessageRow row) {
  if (row.role != _roleSteers) return const [];
  final values = jsonDecode(row.content) as List<dynamic>;
  return [for (final value in values) value as String];
}

String messageTextFromRow(MessageRow row) {
  final parts = steeringPartsFromRow(row);
  return parts.isEmpty ? row.content : parts.join('\n');
}

ChatMessage chatMessageFromRow(
  MessageRow row, {
  List<ActivityStep> steps = const [],
  StoredActivity? storedActivity,
}) {
  return ChatMessage(
    localId: row.localId,
    conversationId: row.conversationId,
    serverMessageId: row.serverMessageId,
    clientMessageId: row.clientMessageId,
    role: chatMessageRoleFromStorage(row.role),
    content: messageTextFromRow(row),
    steeringParts: steeringPartsFromRow(row),
    spokenLines: _spokenLinesFromJson(row.spokenLinesJson),
    createdAt: fromUtcEpochMs(row.createdAtMs),
    steps: steps,
    storedActivity: storedActivity,
    attachments: decodeMessageAttachments(row.attachmentsJson),
  );
}

String? _spokenTurnsToJson(List<SpokenTurn> turns) {
  if (turns.isEmpty) return null;
  return jsonEncode([
    for (final turn in turns) {'isUser': turn.isUser, 'text': turn.text},
  ]);
}

List<SpokenTurn> _spokenTurnsFromJson(String? encoded) {
  if (encoded == null) return const [];
  final turns = (jsonDecode(encoded) as List<Object?>)
      .cast<Map<String, Object?>>();
  return [
    for (final turn in turns)
      (isUser: turn['isUser']! as bool, text: turn['text']! as String),
  ];
}

String? spokenLinesToJson(List<SpokenLine> lines) {
  if (lines.isEmpty) return null;
  return jsonEncode([
    for (final line in lines)
      {'isUser': line.isUser, 'isRequest': line.isRequest, 'text': line.text},
  ]);
}

List<SpokenLine> _spokenLinesFromJson(String? encoded) {
  if (encoded == null) return const [];
  final lines = (jsonDecode(encoded) as List<Object?>)
      .cast<Map<String, Object?>>();
  return [
    for (final line in lines)
      (
        isUser: line['isUser']! as bool,
        isRequest: line['isRequest']! as bool,
        text: line['text']! as String,
      ),
  ];
}

OutboxMessage outboxMessageFromRow(
  OutboxMessageRow row,
  List<OutgoingAttachment> attachments,
) {
  return OutboxMessage(
    clientMessageId: row.clientMessageId,
    conversationId: row.conversationId,
    inboxCardId: row.inboxCardId,
    canShowScreen: row.canShowScreen,
    canControlPhone: row.canControlPhone,
    fromLive: row.fromLive,
    callContext: _spokenTurnsFromJson(row.callContextJson),
    spokenLines: _spokenLinesFromJson(row.spokenLinesJson),
    text: row.content,
    attachments: attachments,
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
    inboxCardId: Value(message.inboxCardId),
    canShowScreen: Value(message.canShowScreen),
    canControlPhone: Value(message.canControlPhone),
    fromLive: Value(message.fromLive),
    callContextJson: Value(_spokenTurnsToJson(message.callContext)),
    spokenLinesJson: Value(spokenLinesToJson(message.spokenLines)),
    content: message.text,
    hasAttachments: Value(message.attachments.isNotEmpty),
    status: outboxStatusToStorage(message.status),
    errorMessage: Value(message.errorMessage),
    attemptCount: Value(message.attemptCount),
    createdAtMs: toUtcEpochMs(message.createdAt),
    updatedAtMs: toUtcEpochMs(message.updatedAt),
  );
}
