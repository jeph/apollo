import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/shared/drawing/drawing_view.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Pip in one of Apollo's windows, which is empty while another one shows him.
class const PipPicture({
  required final KotlinPlayer player,

  /// Draws him in the middle, and returns how many frames a second he wants
  /// from then on, or null.
  required final double? Function(
    Duration now,
    double refreshRate,
    double pixelRatio,
  )
  draw,
  required final Listenable repaint,
  required final AppWindow window,

  /// Null while nobody can see him.
  required final ValueListenable<AppWindow?> shownIn,

  /// Shows him a little longer, without moving him.
  required final ValueListenable<AppWindow?> leftIn,

  /// Only repeats what another picture in the same window draws.
  final bool isCopy = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([shownIn, leftIn]),
      builder: (_, _) {
        final isShown = shownIn.value == window;
        final wasShown = leftIn.value == window;
        return isCopy || wasShown
            ? PlayedPicture(player: player, isShown: isShown || wasShown)
            : DrawingView(
                player: player,
                draw: (now, refreshRate) => draw(now, refreshRate, pixelRatio),
                repaint: repaint,
                isShown: isShown,
              );
      },
    );
  }
}
