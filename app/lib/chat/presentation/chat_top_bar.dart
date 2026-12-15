import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

class FloatingChatControls extends StatelessWidget {
  const new({
    required this.child,
    required this.onOpenMenu,
    required this.onStartNewConversation,
    required this.hidden,
    super.key,
  });

  final Widget child;
  final VoidCallback onOpenMenu;
  final VoidCallback? onStartNewConversation;
  final bool hidden;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      _ChatBody(child: child),
      if (!hidden)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ChatTopBar(
            onOpenMenu: onOpenMenu,
            onStartNewConversation: onStartNewConversation,
          ),
        ),
    ],
  );
}

class _ChatBody extends InheritedWidget {
  const new({required super.child});

  @override
  bool updateShouldNotify(_ChatBody oldWidget) => false;
}

class ChatTopBar extends StatelessWidget {
  const new({
    required this.onOpenMenu,
    this.title,
    this.onStartNewConversation,
    super.key,
  });

  final VoidCallback onOpenMenu;
  final String? title;
  final VoidCallback? onStartNewConversation;

  static bool compactInput(MediaQueryData media) =>
      media.viewInsets.bottom > 0 &&
      media.size.height - media.viewInsets.bottom < 360;

  @override
  Widget build(BuildContext context) {
    final navigation = ChatNavigation.of(context);
    final titleOnly =
        context.dependOnInheritedWidgetOfExactType<_ChatBody>() != null;
    final heading = title ?? (isDesktop ? 'New conversation' : null);
    final colors = context.apolloColors;
    return SafeArea(
      bottom: false,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: isDesktop
            ? BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.line)),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: [
              if (isDesktop && navigation == ChatNavigation.split)
                const SizedBox(width: 48)
              else if (titleOnly)
                const SizedBox(width: 40)
              else
                ApolloRoundIconButton(
                  tooltip: switch (navigation) {
                    ChatNavigation.phone => 'Conversations',
                    ChatNavigation.collapsed => 'Expand sidebar',
                    ChatNavigation.split => 'Collapse sidebar',
                  },
                  transparent: isDesktop,
                  onPressed: onOpenMenu,
                  icon: const Icon(Icons.menu_rounded),
                ),
              if (heading != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    heading,
                    textAlign: TextAlign.center,
                    style: ApolloTypography.barTitle(colors)
                        .copyWith(fontSize: isDesktop ? 15 : null),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ] else
                const Spacer(),
              if (!titleOnly && onStartNewConversation != null) ...[
                const SizedBox(width: 8),
                ApolloRoundIconButton(
                  tooltip: 'New conversation',
                  onPressed: onStartNewConversation,
                  icon: const Icon(Icons.add_comment_outlined),
                ),
              ] else if (heading != null)
                const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}
