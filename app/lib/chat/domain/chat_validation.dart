import 'dart:convert';

import 'package:apollo/chat/domain/chat_constants.dart';

final RegExp _identifierPattern = RegExp(
  '^[A-Za-z0-9][A-Za-z0-9._-]{0,${maxChatIdentifierLength - 1}}\$',
);
final RegExp _whitespaceCollapsePattern = RegExp(r'\s+');

bool isValidConversationId(String raw) =>
    _conversationIdValidationError(raw) == null;

bool isValidClientMessageId(String raw) =>
    _identifierValidationError(raw) == null;

String validateConversationId(String raw) {
  final error = _conversationIdValidationError(raw);
  if (error != null) {
    throw ArgumentError.value(raw, 'conversationId', error);
  }
  return raw;
}

String validateClientMessageId(String raw) {
  final error = _identifierValidationError(raw);
  if (error != null) {
    throw ArgumentError.value(raw, 'clientMessageId', error);
  }
  return raw;
}

String? outgoingMessageValidationError(String raw) {
  if (raw.trim().isEmpty) {
    return 'message text must not be empty';
  }
  if (utf8.encode(raw).length > maxOutgoingMessageTextBytes) {
    return 'message text exceeds $maxOutgoingMessageTextBytes bytes';
  }
  return null;
}

String validateOutgoingMessageText(String raw) {
  final error = outgoingMessageValidationError(raw);
  if (error != null) {
    throw ArgumentError.value(raw, 'text', error);
  }
  return raw;
}

String deriveMessagePreview(String content) {
  final collapsed = content.replaceAll(_whitespaceCollapsePattern, ' ').trim();
  if (collapsed.isEmpty) {
    return '';
  }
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

String? _identifierValidationError(String raw) {
  if (raw.isEmpty || raw.length > maxChatIdentifierLength) {
    return 'must be between 1 and $maxChatIdentifierLength characters';
  }
  if (raw.contains('..') || !_identifierPattern.hasMatch(raw)) {
    return 'contains invalid characters';
  }
  return null;
}
