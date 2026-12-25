import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

typedef SelectionNote = ({String text, bool isError});

enum SelectionMarkState { none, some, all }

class SelectionMark extends StatelessWidget {
  const new({required this.state, super.key});

  final SelectionMarkState state;

  static double get size => isDesktop ? 19 : 20;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final icon = switch (state) {
      SelectionMarkState.none => null,
      SelectionMarkState.some => Icons.remove_rounded,
      SelectionMarkState.all => Icons.check_rounded,
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: icon == null ? null : colors.accent,
        border: icon == null
            ? Border.all(color: colors.ink3, width: 1.75)
            : null,
      ),
      child: icon == null
          ? null
          : Icon(icon, size: size - 5, color: colors.accentInk),
    );
  }
}

/// What is picked in the conversation list, and what to do with it.
class ConversationSelectionBar extends StatelessWidget {
  const new({
    required this.title,
    required this.note,
    required this.deleteLabel,
    required this.compact,
    required this.onClear,
    required this.onRename,
    required this.onDelete,
    super.key,
  });

  static const height = 64.0;
  static const compactHeight = 49.0;
  static const _maxTextScale = 1.3;

  final String title;
  final SelectionNote? note;
  final String deleteLabel;

  /// Whether the bar takes the place of the sidebar's footer.
  final bool compact;
  final VoidCallback onClear;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _maxTextScale,
      child: Container(
        height: compact ? compactHeight : height,
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 10),
        decoration: BoxDecoration(
          color: colors.raise,
          borderRadius: BorderRadius.circular(height / 2),
          border: Border.all(color: colors.line2),
        ),
        child: Row(
          children: [
            ApolloRoundIconButton(
              tooltip: 'Clear selection',
              onPressed: onClear,
              transparent: true,
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
            const SizedBox(width: 4),
            Expanded(child: _buildSummary(colors)),
            if (onRename case final rename?) ...[
              const SizedBox(width: 4),
              ApolloRoundIconButton(
                tooltip: 'Rename',
                onPressed: rename,
                transparent: true,
                icon: const Icon(
                  Icons.drive_file_rename_outline_rounded,
                  size: 20,
                ),
              ),
            ],
            const SizedBox(width: 4),
            _DeleteButton(label: deleteLabel, onPressed: onDelete),
          ],
        ),
      ),
    );
  }

  Widget _buildSummary(ApolloColors colors) => Semantics(
    liveRegion: true,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: ApolloTypography.barTitle(colors)
              .copyWith(fontSize: compact ? 14 : 15.5, height: 18 / 14),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (note case final note?)
          Text(
            note.text,
            style: ApolloTypography.caption(colors).copyWith(
              fontSize: compact ? 12 : null,
              fontWeight: FontWeight.w400,
              color: note.isError ? colors.alert : colors.ink2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    ),
  );
}

class _DeleteButton extends StatelessWidget {
  const new({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final color = onPressed == null ? colors.ink3 : colors.alert;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: Material(
        color: colors.popSunk,
        shape: const StadiumBorder(),
        child: ApolloInkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: Container(
            height: 40,
            padding: const EdgeInsets.only(left: 12, right: 15),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.delete_outline_rounded, size: 18, color: color),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: ApolloTypography.segmentLabel(color)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
