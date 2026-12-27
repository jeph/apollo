import 'package:apollo/appearance/presentation/apollo_choice_saver.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

typedef ApolloChoice<T> = ({
  T value,
  String title,
  String? description,
  Widget? picture,
});

/// A settings page to choose one of several values, which is saved at once.
class const ApolloChoicePage<T>({
  required final String title,
  required final List<ApolloChoice<T>> choices,
  required final T selected,
  required final Future<void> Function(T value) onSelected,

  /// Shown at a choice that couldn't be saved.
  required final String failure,
  required final String note,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ApolloChoiceSaver(
    selected: selected,
    onSelected: onSelected,
    builder:
        (context, {required isSelected, required hasFailed, required choose}) =>
            ApolloSettingsPage(
              title: title,
              children: [
                ApolloGroupedCard(
                  rows: [
                    for (final choice in choices)
                      ApolloChoiceRow(
                        choice: choice,
                        selected: isSelected(choice.value),
                        failure: hasFailed(choice.value) ? failure : null,
                        onTap: () => choose(choice.value),
                      ),
                  ],
                ),
                ApolloSettingsNote(note),
              ],
            ),
  );
}

class const ApolloChoiceRow<T>({
  required final ApolloChoice<T> choice,
  required final bool selected,
  required final String? failure,
  required final VoidCallback onTap,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: ApolloInkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              spacing: 12,
              children: [
                ?choice.picture,
                Expanded(
                  child: _ChoiceText(
                    title: choice.title,
                    description: choice.description,
                    failure: failure,
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_rounded,
                    size: 22,
                    color: context.apolloColors.accent,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class const _ChoiceText({
  required final String title,
  required final String? description,
  required final String? failure,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final caption = ApolloTypography.caption(colors);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: ApolloTypography.body(colors)),
        if (description case final description?)
          Text(description, style: caption.copyWith(color: colors.ink2)),
        if (failure case final failure?)
          Semantics(
            liveRegion: true,
            child: Text(failure, style: caption.copyWith(color: colors.alert)),
          ),
      ],
    );
  }
}
