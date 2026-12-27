import 'dart:async';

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
}) extends StatefulWidget {
  @override
  State<ApolloChoicePage<T>> createState() => _ApolloChoicePageState<T>();
}

class _ApolloChoicePageState<T>() extends State<ApolloChoicePage<T>> {
  late T _selected = widget.selected;
  ({T value})? _unsaved;

  Future<void> _choose(T value) async {
    var failed = false;
    try {
      await widget.onSelected(value);
    } on Exception {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _unsaved = failed ? (value: value) : null;
      if (!failed) _selected = value;
    });
  }

  @override
  Widget build(BuildContext context) => ApolloSettingsPage(
    title: widget.title,
    children: [
      ApolloGroupedCard(rows: widget.choices.map(_row).toList()),
      ApolloSettingsNote(widget.note),
    ],
  );

  Widget _row(ApolloChoice<T> choice) {
    final isSelected = choice.value == _selected;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        child: ApolloInkWell(
          onTap: () => unawaited(_choose(choice.value)),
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
                      failure: _unsaved == (value: choice.value)
                          ? widget.failure
                          : null,
                    ),
                  ),
                  if (isSelected)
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
