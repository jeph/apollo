import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/birthday.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String describeBirthday(Birthday birthday) =>
    '${_monthNames[birthday.month - 1]} ${birthday.day}';

/// The birthday is null to remove it.
typedef BirthdayChoice = ({Birthday? birthday});

class const BirthdayDialog({required final Birthday? birthday, super.key})
    extends StatefulWidget {
  @override
  State<BirthdayDialog> createState() => _BirthdayDialogState();
}

class _BirthdayDialogState() extends State<BirthdayDialog> {
  late int? _month = widget.birthday?.month;
  late int? _day = widget.birthday?.day;

  Birthday? get _birthday => switch ((_month, _day)) {
    (final month?, final day?) => (month: month, day: day),
    _ => null,
  };

  int get _dayCount => switch (_month) {
    null => 31,
    final month => longestMonthLength(month),
  };

  void _chooseMonth(int? month) => setState(() {
    _month = month;
    if (_day case final day? when day > _dayCount) _day = null;
  });

  void _close(Birthday? birthday) =>
      Navigator.of(context).pop<BirthdayChoice>((birthday: birthday));

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final birthday = _birthday;
    return AlertDialog(
      constraints: isDesktop
          ? const BoxConstraints(minWidth: 280, maxWidth: 400)
          : null,
      scrollable: true,
      title: Text('Your birthday', style: ApolloTypography.title(colors)),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            _field(
              label: 'Month',
              value: _month,
              names: _monthNames,
              onChanged: _chooseMonth,
            ),
            _field(
              label: 'Day',
              value: _day,
              names: [for (var day = 1; day <= _dayCount; day++) '$day'],
              onChanged: (day) => setState(() => _day = day),
            ),
            if (birthday == (month: 2, day: 29))
              Text(
                'February 28 in other years',
                style: ApolloTypography.caption(colors)
                    .copyWith(color: colors.ink2),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: ApolloTypography.quietButtonLabel(colors.ink2),
          ),
        ),
        if (widget.birthday != null)
          TextButton(
            onPressed: () => _close(null),
            child: Text(
              'Remove',
              style: ApolloTypography.quietButtonLabel(colors.alert),
            ),
          ),
        TextButton(
          onPressed: birthday == null ? null : () => _close(birthday),
          child: Text(
            'Save',
            style: ApolloTypography.quietButtonLabel(
              birthday == null ? colors.ink3 : colors.accent,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _field({
    required String label,
    required int? value,
    required List<String> names,
    required ValueChanged<int?> onChanged,
  }) => ScrollbarTheme(
    data: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(context.apolloColors.line2),
    ),
    child: MergeSemantics(
      child: Semantics(
        label: value == null ? null : label,
        child: DropdownButtonFormField<int>(
          key: ValueKey(label),
          initialValue: value,
          isExpanded: true,
          menuMaxHeight: 320,
          borderRadius: ApolloRadii.cardBorder,
          dropdownColor: context.apolloColors.raise,
          decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.never,
          ),
          items: [
            for (final (index, name) in names.indexed)
              DropdownMenuItem(value: index + 1, child: Text(name)),
          ],
          onChanged: onChanged,
        ),
      ),
    ),
  );
}
