import 'package:apollo/appearance/presentation/apollo_colors.dart';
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
    return SizedBox.square(
      dimension: 40,
      child: IconButton(
        tooltip: isStarting ? 'Stop starting Live' : 'Talk live',
        onPressed: isStarting ? onCancel : onStart,
        style: IconButton.styleFrom(
          backgroundColor: isBlocked
              ? colors.accent.withValues(alpha: 0.4)
              : colors.accent,
          foregroundColor: colors.accentInk,
        ),
        icon: isStarting
            ? SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.accentInk,
                ),
              )
            : const Icon(Icons.graphic_eq_rounded, size: 22),
      ),
    );
  }
}

/// Starts a Live call that shares the screen.
class ShareScreenButton extends StatelessWidget {
  const new({required this.isBlocked, required this.onPressed, super.key});

  /// Looks turned off, but a tap still says why.
  final bool isBlocked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return SizedBox.square(
      dimension: 40,
      child: IconButton(
        tooltip: 'Share screen',
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: colors.wash,
          foregroundColor: isBlocked
              ? colors.accent.withValues(alpha: 0.4)
              : colors.accent,
        ),
        icon: const Icon(Icons.present_to_all_rounded, size: 22),
      ),
    );
  }
}
