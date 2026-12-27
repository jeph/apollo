import 'dart:convert';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';

final RegExp _identifierPattern = RegExp(
  '^[A-Za-z0-9][A-Za-z0-9._-]{0,${maxChatIdentifierLength - 1}}\$',
);
final RegExp _promptIdPattern = RegExp(
  '^[A-Za-z0-9][A-Za-z0-9._:-]{0,${maxChatIdentifierLength - 1}}\$',
);
final RegExp _whitespaceCollapsePattern = RegExp(r'\s+');
final RegExp _disallowedControlCharsPattern = RegExp(
  r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F]',
);
final RegExp _invisibleTitleCharsPattern = RegExp(
  '[\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF]',
);

bool isValidConversationId(String raw) =>
    _conversationIdValidationError(raw) == null;

bool isValidClientMessageId(String raw) =>
    _identifierValidationError(raw) == null;

bool isValidPromptId(String raw) =>
    _validatePatternIdentifier(raw, _promptIdPattern) == null;

String validateConversationId(String raw) =>
    _checked(raw, 'conversationId', _conversationIdValidationError(raw));

String validateClientMessageId(String raw) =>
    _checked(raw, 'clientMessageId', _identifierValidationError(raw));

String _checked(String raw, String name, String? error) =>
    error == null ? raw : throw ArgumentError.value(raw, name, error);

String? outgoingMessageValidationError(
  String raw, {
  List<OutgoingAttachment> attachments = const [],
}) {
  if (attachments.isEmpty && raw.trim().isEmpty) {
    return 'message text must not be empty';
  }
  if (utf8.encode(raw).length > maxOutgoingMessageTextBytes) {
    return 'message text exceeds $maxOutgoingMessageTextBytes bytes';
  }
  return outgoingAttachmentValidationError(attachments);
}

String validateOutgoingMessageText(
  String raw, {
  List<OutgoingAttachment> attachments = const [],
}) => _checked(
  raw,
  'text',
  outgoingMessageValidationError(raw, attachments: attachments),
);

String? conversationTitleValidationError(String raw) {
  if (_disallowedControlCharsPattern.hasMatch(raw)) {
    return 'Title must not contain control characters';
  }
  final cleaned = _normalizeTitleText(raw);
  if (cleaned.isEmpty) {
    return 'Title must not be empty';
  }
  if (cleaned.runes.length > maxConversationTitleLength) {
    return 'Title must be at most $maxConversationTitleLength characters';
  }
  return null;
}

String validateConversationTitle(String raw) => _normalizeTitleText(
  _checked(raw, 'title', conversationTitleValidationError(raw)),
);

String _normalizeTitleText(String raw) {
  final stripped = raw.replaceAll(_invisibleTitleCharsPattern, '');
  return stripped.replaceAll(_whitespaceCollapsePattern, ' ').trim();
}

/// What the voice said last, unless Hermes was asked something since.
String? newestVoiceAnswer(List<SpokenLine> lines) {
  final line = lines.reversed
      .where((line) => line.isRequest || !line.isUser)
      .firstOrNull;
  return line == null || line.isRequest ? null : line.text;
}

String messagePreviewSource(
  String content,
  List<AttachmentMetadata> files, {
  List<SpokenLine> spokenLines = const [],
}) {
  if (newestVoiceAnswer(spokenLines) case final answer?) return answer;
  if (content.trim().isNotEmpty) return content;
  if (files.isEmpty) return spokenLines.lastOrNull?.text ?? 'Stopped';
  return isVoiceMessage(content, files) ? 'Voice message' : files.first.name;
}

String _collapseWhitespace(String content) =>
    content.replaceAll(_whitespaceCollapsePattern, ' ').trim();

bool isPreviewOf(String preview, String content) {
  final start = preview.endsWith('…')
      ? preview.substring(0, preview.length - 1)
      : preview;
  return _collapseWhitespace(content).startsWith(start);
}

String deriveMessagePreview(String content) {
  final collapsed = _collapseWhitespace(content);
  final runes = collapsed.runes;
  if (runes.length <= maxConversationPreviewCharacters) {
    return collapsed;
  }
  final truncated = String.fromCharCodes(
    runes.take(maxConversationPreviewCharacters - 1),
  ).trimRight();
  return '$truncated…';
}

String? _conversationIdValidationError(String raw) {
  final baseError = _identifierValidationError(raw);
  if (baseError != null) {
    return baseError;
  }
  if (raw.toLowerCase() == inboxConversationId) {
    return 'conversationId "$inboxConversationId" is reserved';
  }
  return null;
}

String? _identifierValidationError(String raw) =>
    _validatePatternIdentifier(raw, _identifierPattern);

String? _validatePatternIdentifier(String raw, RegExp pattern) {
  if (raw.isEmpty || raw.length > maxChatIdentifierLength) {
    return 'must be between 1 and $maxChatIdentifierLength characters';
  }
  if (raw.contains('..') || !pattern.hasMatch(raw)) {
    return 'contains invalid characters';
  }
  return null;
}
