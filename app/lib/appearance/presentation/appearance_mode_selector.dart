import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:material_ui/material_ui.dart';

class const AppearanceModeSelector({
  required final AppearanceMode selected,
  required final ValueChanged<AppearanceMode> onChanged,
  super.key,
}) extends StatelessWidget {
  static const List<ApolloSegmentOption<AppearanceMode>> _options = [
    ApolloSegmentOption(
      value: AppearanceMode.auto,
      label: 'Auto',
      icon: Icons.contrast_rounded,
    ),
    ApolloSegmentOption(
      value: AppearanceMode.light,
      label: 'Light',
      icon: Icons.light_mode_outlined,
    ),
    ApolloSegmentOption(
      value: AppearanceMode.dark,
      label: 'Dark',
      icon: Icons.dark_mode_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textWidth = MediaQuery.textScalerOf(context).scale(15) * 3;
        if (constraints.maxWidth / _options.length < textWidth + 30) {
          return RadioGroup<AppearanceMode>(
            groupValue: selected,
            onChanged: (mode) {
              if (mode != null) onChanged(mode);
            },
            child: Column(
              children: [
                for (final option in _options)
                  RadioListTile<AppearanceMode>(
                    value: option.value,
                    title: Text(option.label),
                  ),
              ],
            ),
          );
        }
        return ApolloSegmentedControl<AppearanceMode>(
          options: _options,
          selected: selected,
          onChanged: onChanged,
        );
      },
    );
  }
}
