import 'package:apollo/pilot/data/computer_pilot.dart';
import 'package:apollo/shared/drawing/drawing_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Fills its window with Skydive's ink, for as long as there is a [pilot].
class const InkView({
  required final ValueListenable<ComputerPilot?> pilot,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return ExcludeSemantics(
      child: ValueListenableBuilder(
        valueListenable: pilot,
        builder: (_, pilot, _) => pilot == null
            ? const SizedBox.shrink()
            : DrawingView(
                key: ObjectKey(pilot),
                player: pilot.ink,
                draw: (_, _) {
                  pilot.drawInk(pixelRatio);
                  return null;
                },
                repaint: pilot.inkChanges,
                isShown: true,
              ),
      ),
    );
  }
}
