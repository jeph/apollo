import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

final class const InboxReplyUnavailableException() implements Exception;

@immutable
final class InboxCard with ValueEquality {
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
  List<Object?> get fields => [
    cardId,
    title,
    content,
    createdAt,
    isRead,
    conversationId,
  ];
}
