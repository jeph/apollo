import 'package:apollo/shared/drawing/drawing_view.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Fills his window with Pip.
class const PipView({
  required final KotlinPlayer player,

  /// How wide his bubble is, for screen readers.
  required final double diameter,

  /// What a screen reader says of him.
  required final ValueListenable<String> description,
  required final VoidCallback onTap,

  /// Draws him in the middle, and returns how many frames a second he wants
  /// from then on, or null.
  required final double? Function(
    Duration now,
    double refreshRate,
    double pixelRatio,
  )
  draw,
  required final Listenable repaint,
  required final ValueListenable<bool> isShown,
  required final void Function(PointerEvent event) onPointer,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: onPointer,
      onPointerMove: onPointer,
      onPointerUp: onPointer,
      onPointerCancel: onPointer,
      onPointerSignal: onPointer,
      onPointerPanZoomStart: onPointer,
      onPointerPanZoomUpdate: onPointer,
      onPointerPanZoomEnd: onPointer,
      child: Stack(
        alignment: .center,
        children: [
          ValueListenableBuilder(
            valueListenable: isShown,
            builder: (_, isShown, _) => DrawingView(
              player: player,
              draw: (now, refreshRate) => draw(now, refreshRate, pixelRatio),
              repaint: repaint,
              isShown: isShown,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: description,
            builder: (_, description, _) => Semantics(
              button: true,
              label: description,
              onTap: onTap,
              child: SizedBox.square(dimension: diameter),
            ),
          ),
        ],
      ),
    );
  }
}
