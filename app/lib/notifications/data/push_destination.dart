import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';

String? pushDestination(Map<String, Object?> data) {
  final id = data['conversation_id'];
  if (id is! String) return null;
  return switch (data['kind']) {
    'inbox' when id == inboxConversationId => id,
    'reply' ||
    'waiting' ||
    'question_timeout' ||
    'approval_timeout' ||
    'failure' when isValidConversationId(id) => id,
    _ => null,
  };
}
