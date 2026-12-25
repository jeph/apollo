import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:material_ui/material_ui.dart';

class const SlashCommandAutocomplete({
  required final List<SlashCommandSuggestion> suggestions,
  required final ValueChanged<SlashCommandSuggestion> onSelect,
  super.key,
}) extends StatelessWidget {
  static const double _maxHeight = 224;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;

    return Material(
      key: const ValueKey<String>('slash-command-autocomplete'),
      color: colors.raise,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _maxHeight),
        child: LayoutBuilder(
          builder: (context, constraints) => ListView.builder(
            padding: const EdgeInsets.all(6),
            primary: false,
            shrinkWrap: true,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            itemCount: suggestions.length,
            itemBuilder: (context, index) {
              final suggestion = suggestions[index];
              return _SlashCommandRow(
                suggestion: suggestion,
                maxCommandWidth: constraints.maxWidth * 0.5,
                highlighted: index == 0,
                onTap: () => onSelect(suggestion),
              );
            },
          ),
        ),
      ),
    );
  }
}

class const _SlashCommandRow({
  required final SlashCommandSuggestion suggestion,
  required final double maxCommandWidth,
  required final bool highlighted,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;

    return Semantics(
      button: true,
      label: '${suggestion.displayCommand}, ${suggestion.description}',
      child: Material(
        key: ValueKey<String>('slash-command-${suggestion.displayCommand}'),
        color: highlighted ? colors.popSunk : Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: ApolloInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxCommandWidth),
                  child: Text(
                    suggestion.displayCommand,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ApolloTypography.mono(colors).copyWith(
                      fontSize: 14,
                      height: 20 / 14,
                      fontWeight: FontWeight.w500,
                      color: colors.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    suggestion.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ApolloTypography.rowValue(colors).copyWith(
                      fontSize: 14.5,
                      height: 20 / 14.5,
                      color: colors.ink2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
