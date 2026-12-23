import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_header_icons.dart';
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

class ChatPane extends StatelessWidget {
  const new({required this.header, required this.child, super.key});

  final Widget header;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final column = media.size.width > ChatWorkspace.columnWidth
        ? media.copyWith(
            size: Size(ChatWorkspace.columnWidth, media.size.height),
          )
        : media;
    return Column(
      children: [
        header,
        Expanded(
          child: SizedBox(
            width: ChatColumn.paneContentWidth(double.infinity),
            child: MediaQuery(data: column, child: child),
          ),
        ),
      ],
    );
  }
}

class ChatColumn extends SizedBox {
  new({required super.child, super.key})
    : super(width: isDesktop ? ChatWorkspace.columnWidth : null);

  static double paneContentWidth(double paneWidth) =>
      isDesktop ? paneWidth : math.min(paneWidth, ChatWorkspace.columnWidth);

  static double gutter(double width) =>
      isDesktop && width > ChatWorkspace.columnWidth
      ? (width - ChatWorkspace.columnWidth) / 2
      : 0;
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

  static bool compactInput(MediaQueryData media, {required bool hasPrompt}) =>
      media.viewInsets.bottom > 0 &&
      media.size.height - media.viewInsets.bottom < (hasPrompt ? 440 : 360);

  @override
  Widget build(BuildContext context) {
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
              if (titleOnly)
                const SizedBox(width: 40)
              else
                ChatMenuButton(onPressed: onOpenMenu),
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
              if (onStartNewConversation case final start? when !titleOnly) ...[
                const SizedBox(width: 8),
                NewConversationButton(onPressed: start),
              ] else if (heading != null)
                const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}
