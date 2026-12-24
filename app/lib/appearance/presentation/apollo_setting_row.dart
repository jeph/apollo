import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

typedef ApolloSettingAction = ({String label, VoidCallback onPressed});

class ApolloSettingRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    this.description,
    this.error,
    this.value,
    this.trailing,
    this.onTap,
    this.action,
    super.key,
  });

  static const _inlineActionMinLetters = 20;
  static const _textInset = 52.0;
  static const _buttonPadding = 12.0;

  final IconData icon;
  final String title;
  final String? description;
  final String? error;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final ApolloSettingAction? action;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final colors = context.apolloColors;
      final button = switch (action) {
        null => null,
        final action => TextButton(
          onPressed: action.onPressed,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: _buttonPadding),
          ),
          child: Text(
            action.label,
            semanticsLabel: '${action.label}, $title',
            style: ApolloTypography.segmentLabel(colors.accent),
          ),
        ),
      };
      final letterSize = MediaQuery.textScalerOf(context)
          .scale(ApolloTypography.body(colors).fontSize!);
      final inline =
          trailing == null &&
          constraints.maxWidth >= letterSize * _inlineActionMinLetters;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _summary(colors)),
              if (inline && button != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: button,
                ),
            ],
          ),
          if (!inline && button != null)
            Padding(
              padding: const EdgeInsets.only(
                left: _textInset - _buttonPadding,
                right: 8,
                bottom: 8,
              ),
              child: button,
            ),
        ],
      );
    },
  );

  Widget _summary(ApolloColors colors) => MergeSemantics(
    child: ApolloInkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 22, color: colors.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: ApolloTypography.body(colors)),
                  if (error ?? description case final detail?)
                    Semantics(
                      liveRegion: error != null,
                      child: Text(
                        detail,
                        style: ApolloTypography.caption(colors).copyWith(
                          color: error == null ? colors.ink2 : colors.alert,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (value case final value?) ...[
              const SizedBox(width: 12),
              Text(value, style: ApolloTypography.rowValue(colors)),
            ],
            if (trailing case final trailing?) ...[
              const SizedBox(width: 12),
              trailing,
            ],
          ],
        ),
      ),
    ),
  );
}
