import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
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
    return SafeArea(
      bottom: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: [
              if (navigation == ChatNavigation.split)
                const SizedBox(width: 48)
              else
                ApolloRoundIconButton(
                  tooltip: phone ? 'Conversations' : 'Expand sidebar',
                  onPressed: onOpenMenu,
                  icon: Icon(
                    phone
                        ? Icons.drag_handle_rounded
                        : Icons.view_sidebar_outlined,
                  ),
                ),
              if (title case final title?) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: ApolloTypography.barTitle(context.apolloColors),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ] else if (title != null)
                const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}
