import 'dart:convert';

import 'package:apollo/chat/domain/chat_constants.dart';

final RegExp _identifierPattern = RegExp(
  '^[A-Za-z0-9][A-Za-z0-9._-]{0,${maxChatIdentifierLength - 1}}\$',
);
final RegExp _whitespaceCollapsePattern = RegExp(r'\s+');

String validateConversationId(String raw) {
  final validated = _validateIdentifier(raw, 'conversationId');
  if (validated.toLowerCase() == inboxConversationId) {
    throw ArgumentError.value(
      raw,
      'conversationId',
      'conversationId "$inboxConversationId" is reserved',
    );
  }
  return validated;
}

String validateClientMessageId(String raw) {
  return _validateIdentifier(raw, 'clientMessageId');
}

String validateOutgoingMessageText(String raw) {
  if (raw.trim().isEmpty) {
    throw ArgumentError.value(raw, 'text', 'message text must not be empty');
  }
  if (utf8.encode(raw).length > maxOutgoingMessageTextBytes) {
    throw ArgumentError.value(
      raw.length,
      'text',
      'message text exceeds $maxOutgoingMessageTextBytes bytes',
    );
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

String _validateIdentifier(String raw, String fieldName) {
  if (raw.isEmpty || raw.length > maxChatIdentifierLength) {
    throw ArgumentError.value(
      raw,
      fieldName,
      'must be between 1 and $maxChatIdentifierLength characters',
    );
  }
  if (raw.contains('..') || !_identifierPattern.hasMatch(raw)) {
    throw ArgumentError.value(raw, fieldName, 'contains invalid characters');
  }
  return raw;
}
