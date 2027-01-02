import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';

abstract interface class NotificationService() {
  Future<bool> allow(PairedGateway gateway);
  void attach(PairedGateway gateway, void Function(String) navigate);
  void setForeground({required bool active});
  void detach();
  Future<void> forget(PairedGateway gateway);
  void dispose();
}

Future<Map<String, int>> cachedNotificationReads(ChatService chat) async {
  final (conversations, inboxRead) = await (
    chat.watchConversations().first,
    chat.inboxReadThrough(),
  ).wait;
  return {
    inboxConversationId: ?inboxRead,
    for (final conversation in conversations)
      conversation.id: ?conversation.lastReadMessageId,
  };
}
