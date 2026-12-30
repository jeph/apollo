import 'dart:convert';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/shared/utc_epoch.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:drift/drift.dart';

const _roleUser = 'user';
const _roleAssistant = 'assistant';
const _roleSteers = 'user_steers';

({String role, String content}) messageBodyToStorage(
  IncomingChatMessage message,
) {
  if (message.steeringParts.isNotEmpty) {
    return (role: _roleSteers, content: jsonEncode(message.steeringParts));
  }
  final role = switch (message.role) {
    ChatMessageRole.user => _roleUser,
    ChatMessageRole.assistant => _roleAssistant,
  };
  return (role: role, content: message.content);
}

ChatMessageRole chatMessageRoleFromStorage(String raw) {
  return switch (raw) {
    _roleUser || _roleSteers => ChatMessageRole.user,
    _roleAssistant => ChatMessageRole.assistant,
    _ => throw FormatException('Unknown stored chat message role: $raw'),
  };
}

Conversation conversationFromRow(ConversationRow row) {
  return Conversation(
    id: row.id,
    title: row.title,
    emoji: row.emoji,
    latestMessageId: row.latestMessageId,
    lastReadMessageId: row.lastReadMessageId,
    latestMessagePreview: row.latestMessagePreview,
    updatedAt: fromUtcEpochMs(row.updatedAtMs),
  );
}

ActivityStep activityStepFromRow(ActivityStepRow row) {
  return ActivityStep(
    stepId: row.stepId,
    kind: ActivityStepKind.values.byName(row.kind),
    status: ActivityStepStatus.values.byName(row.status),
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
    kind: step.kind.name,
    status: step.status.name,
    durationMs: Value(step.durationMs),
    textContent: Value(step.text),
    toolName: Value(step.toolName),
    arguments: Value(step.arguments),
    result: Value(step.result),
    error: Value(step.error),
  );
}

List<String> statusesFromJson(String encoded) =>
    (jsonDecode(encoded) as List<Object?>).cast<String>();

String? encodeMessageAttachments(List<ChatAttachment> attachments) {
  if (attachments.isEmpty) return null;
  return jsonEncode([
    for (final file in attachments)
      {
        'id': file.id,
        'name': file.name,
        'mimeType': file.mimeType,
        'sizeBytes': file.sizeBytes,
        'inlineImage': file.inlineImage,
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
          inlineImage: file['inlineImage']! as bool,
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
    spokenLines: spokenLinesFromJson(row.spokenLinesJson),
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

List<SpokenLine> spokenLinesFromJson(String? encoded) {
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
    canControlAndroid: row.canControlAndroid,
    fromLive: row.fromLive,
    wasTyped: row.wasTyped,
    callContext: _spokenTurnsFromJson(row.callContextJson),
    spokenLines: spokenLinesFromJson(row.spokenLinesJson),
    text: row.content,
    attachments: attachments,
    status: OutboxMessageStatus.values.byName(row.status),
    attemptCount: row.attemptCount,
    createdAt: fromUtcEpochMs(row.createdAtMs),
  );
}

OutboxMessagesTableCompanion outboxMessageToCompanion(OutboxMessage message) {
  return OutboxMessagesTableCompanion.insert(
    clientMessageId: message.clientMessageId,
    conversationId: message.conversationId,
    inboxCardId: Value(message.inboxCardId),
    canShowScreen: message.canShowScreen,
    canControlAndroid: message.canControlAndroid,
    fromLive: message.fromLive,
    wasTyped: message.wasTyped,
    callContextJson: Value(_spokenTurnsToJson(message.callContext)),
    spokenLinesJson: Value(spokenLinesToJson(message.spokenLines)),
    content: message.text,
    hasAttachments: message.attachments.isNotEmpty,
    status: message.status.name,
    attemptCount: message.attemptCount,
    createdAtMs: toUtcEpochMs(message.createdAt),
  );
}
