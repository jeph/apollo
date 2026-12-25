import 'dart:convert';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';

final RegExp _identifierPattern = RegExp(
  '^[A-Za-z0-9][A-Za-z0-9._-]{0,${maxChatIdentifierLength - 1}}\$',
);
final RegExp _promptIdPattern = RegExp(
  '^[A-Za-z0-9][A-Za-z0-9._:-]{0,${maxChatIdentifierLength - 1}}\$',
);
final RegExp _whitespaceCollapsePattern = RegExp(r'\s+');
final RegExp _invisibleTitleCharsPattern = RegExp(
  '[\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF]',
);

bool isValidConversationId(String raw) =>
    _conversationIdValidationError(raw) == null;

bool isValidClientMessageId(String raw) =>
    _identifierValidationError(raw) == null;

bool isValidPromptId(String raw) => _promptIdValidationError(raw) == null;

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

String validatePromptId(String raw) {
  final error = _promptIdValidationError(raw);
  if (error != null) {
    throw ArgumentError.value(raw, 'promptId', error);
  }
  return raw;
}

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
}) {
  final error = outgoingMessageValidationError(raw, attachments: attachments);
  if (error != null) {
    throw ArgumentError.value(raw, 'text', error);
  }
  return raw;
}

String? conversationTitleValidationError(String raw) {
  if (_containsDisallowedControlChar(raw)) {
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

String validateConversationTitle(String raw) {
  final error = conversationTitleValidationError(raw);
  if (error != null) {
    throw ArgumentError.value(raw, 'title', error);
  }
  return _normalizeTitleText(raw);
}

String _normalizeTitleText(String raw) {
  final stripped = raw.replaceAll(_invisibleTitleCharsPattern, '');
  return stripped.replaceAll(_whitespaceCollapsePattern, ' ').trim();
}

bool _containsDisallowedControlChar(String raw) {
  for (final codePoint in raw.runes) {
    final isAllowedWhitespace =
        codePoint == 0x09 || codePoint == 0x0A || codePoint == 0x0D;
    if (isAllowedWhitespace) {
      continue;
    }
    if (codePoint < 0x20 || (codePoint >= 0x7F && codePoint <= 0x9F)) {
      return true;
    }
  }
  return false;
}

String messagePreviewSource(String content, List<AttachmentMetadata> files) {
  if (files.isEmpty || content.trim().isNotEmpty) return content;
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

String? _promptIdValidationError(String raw) =>
    _validatePatternIdentifier(raw, _promptIdPattern);

String? _validatePatternIdentifier(String raw, RegExp pattern) {
  if (raw.isEmpty || raw.length > maxChatIdentifierLength) {
    return 'must be between 1 and $maxChatIdentifierLength characters';
  }
  if (raw.contains('..') || !pattern.hasMatch(raw)) {
    return 'contains invalid characters';
  }
  return null;
}
