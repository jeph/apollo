import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:material_ui/material_ui.dart';

class BubblePanel extends StatelessWidget {
  const new({
    required this.controller,
    required this.panelKey,
    required this.switcher,
    required this.animateSelection,
    required this.onSelect,
    required this.onOpenInbox,
    required this.onDismiss,
    required this.onLayout,
    super.key,
  });
  final ChatController controller;
  final GlobalKey panelKey;
  final bool switcher;
  final bool animateSelection;
  final void Function(String? id, {int? messageId}) onSelect;
  final VoidCallback onOpenInbox;
  final VoidCallback onDismiss;
  final VoidCallback onLayout;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final safe = media.viewPadding;
    final bottom =
        media.size.height - math.max(media.viewInsets.bottom, safe.bottom);
    final top = safe.top + 88;
    final height = math.max<double>(0, bottom - top);
    final width = media.size.width - safe.horizontal;
    onLayout();
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) onDismiss();
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: onDismiss,
              behavior: HitTestBehavior.opaque,
            ),
          ),
          Positioned(
            left: safe.left,
            top: top,
            width: width,
            height: height,
            child: MediaQuery(
              data: media.copyWith(
                size: Size(width, height),
                padding: EdgeInsets.zero,
                viewInsets: EdgeInsets.zero,
                viewPadding: EdgeInsets.zero,
              ),
              child: Material(
                key: panelKey,
                color: context.apolloColors.bg,
                borderRadius: const BorderRadius.all(Radius.circular(32)),
                clipBehavior: Clip.antiAlias,
                child: _reveal(
                  context,
                  ChatDraftScope(
                    key: ObjectKey(controller.page),
                    page: controller.page,
                    allowScreenshot: true,
                    child: _content(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reveal(BuildContext context, Widget child) {
    if (!animateSelection ||
        switcher ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 105),
      curve: Curves.easeOutCubic,
      builder: (_, progress, child) => Align(
        alignment: Alignment.topCenter,
        child: ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: progress,
            child: child,
          ),
        ),
      ),
      child: child,
    );
  }

  Widget _content() {
    if (switcher) {
      return ConversationsScreen(
        surface: ChatSurface.bubble,
        chatController: controller,
        onSelectConversation: onSelect,
        onOpenInbox: onOpenInbox,
        onStartNewConversation: () => onSelect(null),
      );
    }
    if (controller.showingInbox) {
      return InboxScreen(
        cards: controller.inboxCards,
        now: controller.now(),
        onOpenMenu: () => onSelect(''),
        onStartNewConversation: () => onSelect(null),
        onOpenCard: controller.openInboxCard,
        onRead: (id) => unawaited(controller.markInboxRead(id)),
      );
    }
    if (controller.activeConversationId == null &&
        controller.activeInboxCard == null) {
      return NewConversationScreen(
        now: controller.now(),
        recentConversations: controller.conversations,
        onOpenMenu: () => onSelect(''),
        onOpenConversation: onSelect,
        connectionSnapshot: controller.connectionSnapshot,
        onSubmitMessage: controller.submitMessage,
        slashCommands: controller.slashCommands,
        composerError: controller.composerError,
      );
    }
    return ConversationScreen.fromController(
      controller: controller,
      onOpenMenu: null,
    );
  }
}
