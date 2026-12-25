import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

/// Pops with true once the user confirms.
class DeleteConversationsDialog extends StatelessWidget {
  const new({required this.deleting, required this.keeping, super.key});

  static const _namedTitles = 3;
  static const _width = BoxConstraints(minWidth: 280, maxWidth: 400);

  /// The titles of the conversations to delete.
  final List<String> deleting;

  /// The titles of picked conversations that Hermes is still working on.
  final List<String> keeping;

  static String _names(List<String> titles) {
    final quoted = [for (final title in titles) '"$title"'];
    if (quoted.length == 1) return quoted.single;
    if (quoted.length <= _namedTitles) {
      final others = quoted.take(quoted.length - 1).join(', ');
      return '$others and ${quoted.last}';
    }
    final named = quoted.take(_namedTitles - 1).join(', ');
    return '$named and ${quoted.length - _namedTitles + 1} more';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final device = isDesktop ? 'this computer' : 'this phone';
    return AlertDialog(
      constraints: _width,
      backgroundColor: colors.raise,
      shape: const RoundedRectangleBorder(
        borderRadius: ApolloRadii.dialogBorder,
      ),
      title: Text(
        deleting.length == 1
            ? 'Delete conversation?'
            : 'Delete ${deleting.length} conversations?',
        style: ApolloTypography.title(colors),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_names(deleting)} will be deleted from Hermes and $device.',
            style: ApolloTypography.rowValue(colors),
          ),
          if (keeping.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '${_names(keeping)} will stay because Hermes is still working.',
              style: ApolloTypography.rowValue(colors)
                  .copyWith(color: colors.ink),
            ),
          ],
        ],
      ),
      scrollable: true,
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
            'Delete',
            style: ApolloTypography.quietButtonLabel(colors.alert)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
