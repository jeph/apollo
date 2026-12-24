import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

const _reading =
    'While Hermes works on something you asked in the assistant, it can read '
    'whatever is open on your screen. What it reads goes to your model '
    'provider.';
const _screenIsOn = '“Hermes can see my screen” already allows this.';
const _screenIsOff =
    '“Hermes can see my screen” is off. Phone control needs it, so this turns '
    'it on too.';
const _approval =
    'To operate an app, such as tapping or typing in it, Hermes needs your '
    'approval.';
const _risk =
    'Text on the screen can try to trick Hermes into doing something you '
    'didn’t ask for.';
const _ending =
    'Tap Stop to end control. Dismiss the bubble to end reading too.';
const _nextStep =
    'Android’s accessibility settings open next. Turn on Apollo there.';

Future<bool> confirmPhoneControl(
  BuildContext context, {
  required bool turnsOnScreen,
  required bool opensSettings,
}) async {
  final colors = context.apolloColors;
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      backgroundColor: colors.raise,
      shape: const RoundedRectangleBorder(
        borderRadius: ApolloRadii.dialogBorder,
      ),
      title: Text(
        'Let Hermes control your phone?',
        style: ApolloTypography.title(colors),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          for (final paragraph in [
            if (turnsOnScreen) ...[
              _reading,
              _screenIsOff,
            ] else
              '$_reading $_screenIsOn',
            _approval,
            _risk,
            _ending,
            if (opensSettings) _nextStep,
          ])
            Text(paragraph, style: ApolloTypography.rowValue(colors)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(
            'Cancel',
            style: ApolloTypography.quietButtonLabel(colors.ink2),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(
            turnsOnScreen ? 'Turn on both' : 'Turn on',
            style: ApolloTypography.quietButtonLabel(colors.accent)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  return accepted ?? false;
}
