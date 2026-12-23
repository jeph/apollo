import 'dart:async';

import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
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
  Widget build(BuildContext context) {
    if (place == AssistantPlace.inbox) {
      return ListenableBuilder(
        listenable: chat.conversationListChanges,
        builder: (_, _) => InboxScreen.list(
          cards: chat.inboxCards,
          now: chat.now(),
          onOpenCard: onOpenCard,
          onRead: (throughId) => unawaited(chat.markInboxRead(throughId)),
        ),
      );
    }
    return ConversationsScreen(
      surface: ChatSurface.assistant,
      layout: ConversationListLayout.card,
      chatController: chat,
      onSelectConversation: onOpenChat,
      onOpenInbox: onOpenInbox,
      onStartNewConversation: onNewChat,
    );
  }
}
