import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:material_ui/material_ui.dart';

class ChatTopBar extends StatelessWidget {
  const new({
    required this.onOpenMenu,
    this.title,
    this.subtitle,
    this.showOfflineIndicator = false,
    this.trailing,
    super.key,
  });

  final VoidCallback onOpenMenu;
  final String? title;
  final String? subtitle;
  final bool showOfflineIndicator;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final hasCenter = title != null || subtitle != null;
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
              if (hasCenter) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Center(
                    child: _TopBarCenter(
                      title: title,
                      subtitle: subtitle,
                      showOfflineIndicator: showOfflineIndicator,
                    ),
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ] else if (hasCenter)
                const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBarCenter extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.showOfflineIndicator,
  });

  final String? title;
  final String? subtitle;
  final bool showOfflineIndicator;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final hasTitle = title != null;
    final primaryRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showOfflineIndicator) ...[
          const ApolloHermesDot(connected: false),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            hasTitle ? title! : subtitle!,
            style: hasTitle
                ? ApolloTypography.barTitle(colors)
                : ApolloTypography.barSubtitle(colors),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    if (!hasTitle || subtitle == null) {
      return primaryRow;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        primaryRow,
        Text(
          subtitle!,
          style: ApolloTypography.barSubtitle(colors),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
