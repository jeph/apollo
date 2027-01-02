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

int? pushMessageId(Object? raw) {
  if (raw is! String) return null;
  final id = int.tryParse(raw, radix: 10);
  return id != null && id > 0 && '$id' == raw ? id : null;
}

PushRead? pushRead(Map<String, Object?> data) {
  if (data['kind'] != 'read' ||
      data.containsKey('push_request') ||
      data.containsKey('challenge')) {
    return null;
  }
  final pairing = data['pairing'];
  final id = data['conversation_id'];
  final through = pushMessageId(data['message_id']);
  if (pairing is! String ||
      !validPushNonce(pairing) ||
      id is! String ||
      (id != inboxConversationId && !isValidConversationId(id)) ||
      through == null) {
    return null;
  }
  return (pairing: pairing, conversationId: id, throughId: through);
}

PushTap? localDestination(String? payload) {
  if (payload?.split(':') case [final pairing, final id, ...]
      when validPushNonce(pairing) &&
          (id == inboxConversationId || isValidConversationId(id))) {
    return (pairing: pairing, destination: id);
  }
  return null;
}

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
