import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

class ChatTopBar extends StatelessWidget {
  const new({required this.onOpenMenu, this.title, this.trailing, super.key});

  final VoidCallback onOpenMenu;
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              ApolloRoundIconButton(
                tooltip: 'Menu and settings',
                onPressed: onOpenMenu,
                icon: const Icon(Icons.drag_handle_rounded),
              ),
              if (title != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Center(
                    child: Text(
                      title!,
                      style: ApolloTypography.barTitle(colors),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}
