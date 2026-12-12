import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';

PushChallenge? pushChallenge(Map<String, Object?> data) => switch (data) {
  {
    'push_request': final String id,
    'binding': final String binding,
    'challenge': final String challenge,
  }
      when data.length == 3 =>
    (requestId: id, binding: binding, challenge: challenge),
  _ => null,
};

PushTap? pushTap(Map<String, Object?> data) {
  final pairing = data['pairing'];
  if (pairing is! String || !validPushNonce(pairing)) return null;
  final destination = pushDestination(data);
  return destination == null
      ? null
      : (pairing: pairing, destination: destination);
}

String? pushDestination(Map<String, Object?> data) {
  if (data.containsKey('push_request') || data.containsKey('challenge')) {
    return null;
  }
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
