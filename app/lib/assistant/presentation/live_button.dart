import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Starts a Live call, or gives up on one that is still starting.
class LiveButton extends StatelessWidget {
  const new({
    required this.isStarting,
    required this.isBlocked,
    required this.onStart,
    required this.onCancel,
    super.key,
  });

  final bool isStarting;

  /// Looks turned off, but a tap still says why.
  final bool isBlocked;
  final VoidCallback onStart;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final color = isBlocked
        ? colors.accent.withValues(alpha: 0.4)
        : colors.accent;
    return TextButton.icon(
      onPressed: isStarting ? onCancel : onStart,
      style: TextButton.styleFrom(
        backgroundColor: colors.wash,
        foregroundColor: color,
        iconColor: color,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
        shape: const StadiumBorder(),
        textStyle: ApolloTypography.segmentLabel(color),
      ),
      icon: isStarting
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : const Icon(Icons.graphic_eq_rounded, size: 20),
      label: Text(
        isStarting ? 'Cancel' : 'Live',
        semanticsLabel: isStarting ? 'Stop starting Live' : 'Talk live',
      ),
    );
  }
}
