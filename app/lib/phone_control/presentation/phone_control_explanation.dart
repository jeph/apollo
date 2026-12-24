import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

const _reach =
    'While Hermes works on something you asked in the assistant, it can read '
    'whatever is open and operate any app. What it reads goes to your model '
    'provider.';
const _screen = 'This also turns on “Hermes can see my screen”.';
const _judgement =
    'Hermes decides by itself, even to send messages, buy or delete things. '
    'Apollo doesn’t ask first.';
const _risk =
    'Text on the screen can trick it into something you didn’t ask for.';
const _ending = 'Touching the screen pauses Hermes. Stop ends control.';
const _never =
    'Apollo never types in password fields or uses permission screens.';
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
            _reach,
            if (turnsOnScreen) _screen,
            _judgement,
            _risk,
            _ending,
            _never,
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
