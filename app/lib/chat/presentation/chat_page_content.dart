import 'dart:async';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

Widget chatPageContent(
  ChatController controller, {
  required VoidCallback onOpenMenu,
  required VoidCallback onStartNewConversation,
  required ValueChanged<String> onOpenConversation,
  bool showsChatHeader = true,
  ValueListenable<List<SpokenLine>>? talk,
}) {
  if (controller.showingInbox) {
    return InboxScreen(
      cards: controller.inboxCards,
      now: controller.now(),
      onOpenMenu: onOpenMenu,
      onStartNewConversation: onStartNewConversation,
      onOpenCard: controller.openInboxCard,
      onRead: (throughId) => unawaited(controller.markInboxRead(throughId)),
    );
  }
  if (controller.activeConversationId == null &&
      controller.activeInboxCard == null &&
      talk == null) {
    return NewConversationScreen(
      now: controller.now(),
      recentConversations: controller.conversations,
      slashCommands: controller.slashCommands,
      connectionSnapshot: controller.connectionSnapshot,
      onOpenMenu: onOpenMenu,
      onOpenConversation: onOpenConversation,
      onSubmitMessage: controller.submitMessage,
      composerError: controller.composerError,
    );
  }
  return ConversationScreen.fromController(
    controller: controller,
    onOpenMenu: showsChatHeader ? onOpenMenu : null,
    talk: talk,
  );
}
