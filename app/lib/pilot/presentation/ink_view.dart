import 'package:apollo/shared/drawing/drawing_view.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/widgets.dart';

/// Fills its window with Skydive's ink.
class const InkView({
  required final KotlinPlayer player,
  required final void Function(double pixelRatio) draw,
  required final Listenable repaint,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return ExcludeSemantics(
      child: DrawingView(
        player: player,
        draw: (_, _) {
          draw(pixelRatio);
          return null;
        },
        repaint: repaint,
        isShown: true,
      ),
    );
  }
}
