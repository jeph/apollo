import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:apollo/overlay/domain/bubble_platform.dart' show BubbleAnchor;
import 'package:material_ui/material_ui.dart';

class BubblePanel extends StatelessWidget {
  const new({
    required this.controller,
    required this.panelKey,
    required this.anchor,
    required this.switcher,
    required this.onSelect,
    required this.onOpenInbox,
    required this.onDismiss,
    required this.onLayout,
    super.key,
  });
  final ChatController controller;
  final GlobalKey panelKey;
  final BubbleAnchor anchor;
  final bool switcher;
  final ValueChanged<String?> onSelect;
  final VoidCallback onOpenInbox;
  final VoidCallback onDismiss;
  final VoidCallback onLayout;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final safe = media.viewPadding;
    final bottom =
        media.size.height - math.max(media.viewInsets.bottom, safe.bottom);
    final space = bottom - safe.top;
    final strip = space < 180 ? 0.0 : 80.0;
    final available = math.max<double>(0, space - strip);
    final center =
        safe.top + (media.size.height - safe.vertical) * anchor.fraction;
    final minTop = safe.top + strip;
    final minHeight = math.min<double>(available, 340);
    final top = (center + strip / 2)
        .clamp(minTop, math.max(minTop, bottom - minHeight))
        .toDouble();
    final width = math.min<double>(
      720,
      media.size.width - safe.horizontal - 16,
    );
    final limit = math.max<double>(0, bottom - top);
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
            left: anchor.right ? null : safe.left + 8,
            right: anchor.right ? safe.right + 8 : null,
            top: top,
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: limit),
              child: MediaQuery(
                data: media.copyWith(
                  size: Size(width, limit),
                  padding: EdgeInsets.zero,
                  viewInsets: EdgeInsets.zero,
                  viewPadding: EdgeInsets.zero,
                ),
                child: Material(
                  color: context.apolloColors.bg,
                  borderRadius: BorderRadius.circular(32),
                  clipBehavior: Clip.antiAlias,
                  child: _reveal(
                    context,
                    AnimatedSize(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      alignment: Alignment.topCenter,
                      curve: Curves.easeOutCubic,
                      child: SizeChangedLayoutNotifier(
                        key: panelKey,
                        child: _content(),
                      ),
                    ),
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
    if (switcher || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
      builder: (_, progress, child) => Align(
        alignment: Alignment.topCenter,
        heightFactor: progress,
        child: child,
      ),
      child: child,
    );
  }

  Widget _content() {
    if (switcher) {
      return ConversationsScreen(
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
      return ChatComposer(
        connectionSnapshot: controller.connectionSnapshot,
        onSubmit: controller.submitMessage,
        slashCommands: controller.slashCommands,
        errorText: controller.composerError,
      );
    }
    return KeyedSubtree(
      key: ObjectKey(controller.page),
      child: ConversationScreen.fromController(
        controller: controller,
        onOpenMenu: null,
      ),
    );
  }
}
