import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

class ChatTopBar extends StatelessWidget {
  const new({required this.onOpenMenu, this.title, this.trailing, super.key});

  final VoidCallback onOpenMenu;
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final navigation = ChatNavigation.of(context);
    final phone = navigation == ChatNavigation.phone;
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
              if (navigation == ChatNavigation.split)
                const SizedBox(width: 48)
              else
                ApolloRoundIconButton(
                  tooltip: phone ? 'Conversations' : 'Expand sidebar',
                  transparent: isDesktop,
                  onPressed: onOpenMenu,
                  icon: Icon(
                    phone
                        ? Icons.drag_handle_rounded
                        : Icons.view_sidebar_outlined,
                  ),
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
              ],
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ] else if (heading != null)
                const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}
