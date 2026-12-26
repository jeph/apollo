import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

class const ApolloConfirmDialog({
  required final String title,
  required final Widget content,
  required final String confirmLabel,
  required final Color confirmColor,
  final BoxConstraints? constraints,
  final bool scrollable = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return AlertDialog(
      constraints: constraints,
      scrollable: scrollable,
      title: Text(title, style: ApolloTypography.title(colors)),
      content: content,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            'Cancel',
            style: ApolloTypography.quietButtonLabel(colors.ink2),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            confirmLabel,
            style: ApolloTypography.quietButtonLabel(confirmColor)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
