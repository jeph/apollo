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
class const AssistantAllChats({
  required final ChatController chat,
  required final AssistantPlace place,
  required final SelectConversationCallback onOpenChat,
  required final ValueChanged<InboxCard> onOpenCard,
  required final VoidCallback onOpenInbox,
  required final VoidCallback onNewChat,
  required final FocusNode searchFocus,
  super.key,
}) extends StatelessWidget {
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
      searchFocus: searchFocus,
      onSelectConversation: onOpenChat,
      onOpenInbox: onOpenInbox,
      onStartNewConversation: onNewChat,
    );
  }
}
