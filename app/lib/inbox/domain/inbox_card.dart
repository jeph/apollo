import 'package:meta/meta.dart';

final class InboxReplyUnavailableException implements Exception {
  const new();
}

@immutable
final class InboxCard {
  new({
    required this.cardId,
    required this.title,
    required this.content,
    required DateTime createdAt,
    required this.isRead,
    required this.conversationId,
  }) : createdAt = createdAt.toUtc();

  final int cardId;
  final String? title;
  final String content;
  final DateTime createdAt;
  final bool isRead;
  final String? conversationId;

  String get displayTitle => title ?? 'Hermes';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InboxCard &&
          other.cardId == cardId &&
          other.title == title &&
          other.content == content &&
          other.createdAt == createdAt &&
          other.isRead == isRead &&
          other.conversationId == conversationId;

  @override
  int get hashCode =>
      Object.hash(cardId, title, content, createdAt, isRead, conversationId);
}
