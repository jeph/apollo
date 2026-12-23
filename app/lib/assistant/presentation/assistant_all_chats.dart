import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter/widgets.dart';

/// All chats or the Inbox, without a header. As tall as its content, up to the
/// height it is given.
class AssistantAllChats extends StatelessWidget {
  const new({
    required this.chat,
    required this.place,
    required this.onOpenChat,
    required this.onOpenCard,
    required this.onOpenInbox,
    required this.onNewChat,
    super.key,
  }) : assert(place != AssistantPlace.chat, 'Only lists live here');

  final ChatController chat;
  final AssistantPlace place;
  final SelectConversationCallback onOpenChat;
  final ValueChanged<InboxCard> onOpenCard;
  final VoidCallback onOpenInbox;
  final VoidCallback onNewChat;

  @override
  Widget build(BuildContext context) => const SizedBox(height: 320);
}
