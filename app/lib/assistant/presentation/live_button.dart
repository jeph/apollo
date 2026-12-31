import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:material_ui/material_ui.dart';

/// Starts a call, or gives up on one that is still starting.
class const LiveButton({
  required final CallKind kind,

  /// Where there is no room for it, only the icon shows.
  required final bool showsLabel,
  required final bool isStarting,

  /// Looks turned off, but a tap still says why.
  required final bool isBlocked,

  /// Null while a call of the other kind is starting.
  required final VoidCallback? onStart,
  required final VoidCallback onCancel,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final faded = colors.accent.withValues(alpha: 0.4);
    final color = isBlocked ? faded : colors.accent;
    final onPressed = isStarting ? onCancel : onStart;
    final style = TextButton.styleFrom(
      backgroundColor: colors.wash,
      disabledBackgroundColor: colors.wash,
      foregroundColor: color,
      disabledForegroundColor: faded,
      iconColor: color,
      disabledIconColor: faded,
      minimumSize: const Size(40, 40),
      padding: showsLabel
          ? const EdgeInsets.fromLTRB(12, 0, 16, 0)
          : EdgeInsets.zero,
      shape: const StadiumBorder(),
      textStyle: ApolloTypography.segmentLabel(color),
    );
    final semanticsLabel = isStarting
        ? 'Stop starting ${kind.label}'
        : switch (kind) {
            CallKind.live => 'Talk live',
            CallKind.pilot => 'Start Pilot',
          };
    final icon = isStarting
        ? SizedBox.square(
            dimension: showsLabel ? 18 : 24,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          )
        : Icon(switch (kind) {
            CallKind.live => Icons.graphic_eq_rounded,
            CallKind.pilot => Icons.touch_app_rounded,
          }, size: 20);
    if (showsLabel) {
      return TextButton.icon(
        onPressed: onPressed,
        style: style,
        icon: icon,
        label: Text(
          isStarting ? 'Cancel' : kind.label,
          semanticsLabel: semanticsLabel,
        ),
      );
    }
    return TextButton(
      onPressed: onPressed,
      style: style,
      child: Semantics(
        label: semanticsLabel,
        child: Stack(
          alignment: Alignment.center,
          children: [
            icon,
            if (isStarting) const Icon(Icons.close_rounded, size: 16),
          ],
        ),
      ),
    );
  }
}
