import 'dart:math' as math;

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/shared/hover_label.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

const double _halo = 5;
const double _stroke = 3;
const Color _news = Color(0xFFF5A3D7);

/// A round button of the assistant's row, with its rings and its dot around it.
class const AssistantRowCircle({
  required final String label,
  required final VoidCallback onTap,

  /// What dropping this on the X does, for screen readers.
  required final String removeLabel,
  required final VoidCallback onRemove,
  required final Widget child,
  final bool selected = false,

  /// Whether there is something to outline while this is [selected].
  final bool outlined = true,
  final bool working = false,
  final bool hasNews = false,

  /// What a tap does where the [label] doesn't say so.
  final String? tapHint,
  super.key,
}) extends StatelessWidget {
  static const size = 52.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      onTapHint: tapHint,
      customSemanticsActions: {
        CustomSemanticsAction(label: removeLabel): onRemove,
      },
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              left: -_halo,
              top: -_halo,
              right: -_halo,
              bottom: -_halo,
              child: AnimatedOpacity(
                opacity: selected && outlined ? 1 : 0,
                duration: duration,
                child: CustomPaint(
                  painter: _OutlinePainter(
                    gap: colors.bg,
                    color: working
                        ? colors.accent.withValues(alpha: 0.35)
                        : colors.accent,
                  ),
                ),
              ),
            ),
            if (working)
              Positioned.fill(
                left: -_halo,
                top: -_halo,
                right: -_halo,
                bottom: -_halo,
                child: RepaintBoundary(
                  child: AmbientAnimation(
                    period: const Duration(milliseconds: 1600),
                    // As many as the bubble in this row takes meanwhile.
                    framesPerSecond: 30,
                    builder: (turn) =>
                        CustomPaint(painter: _ArcPainter(turn, colors.accent)),
                  ),
                ),
              ),
            child,
            HoverLabel(
              label: label,
              child: Material(
                type: MaterialType.transparency,
                child: ApolloInkWell(
                  onTap: onTap,
                  customBorder: const CircleBorder(),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Positioned(
              top: -1,
              right: -1,
              child: IgnorePointer(
                child: AnimatedScale(
                  scale: hasNews ? 1 : 0,
                  duration: duration,
                  curve: Curves.easeOutBack,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _news,
                      border: Border.all(color: colors.bg, width: _stroke),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What lies on a circle, lifted off whatever is behind the row.
class const AssistantRowFace({
  required final Widget child,
  final Color? color,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color,
      boxShadow: const [
        BoxShadow(
          color: Color(0x3D17102A),
          offset: Offset(0, 4),
          blurRadius: 12,
        ),
      ],
    ),
    child: child,
  );
}

class const _OutlinePainter({
  required final Color gap,
  required final Color color,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..color = color;
    canvas
      // Apollo's bubble isn't round, so the gap also shows between its lumps.
      ..drawCircle(center, radius - _stroke, Paint()..color = gap)
      ..drawCircle(center, radius - _stroke / 2, outline);
  }

  @override
  bool shouldRepaint(_OutlinePainter oldDelegate) =>
      oldDelegate.gap != gap || oldDelegate.color != color;
}

class const _ArcPainter(final Animation<double> turn, final Color color)
    extends CustomPainter {
  this : super(repaint: turn);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc(
    (Offset.zero & size).deflate(_stroke / 2),
    turn.value * 2 * math.pi - math.pi * 3 / 4,
    math.pi,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..color = color,
  );

  @override
  bool shouldRepaint(_ArcPainter oldDelegate) =>
      oldDelegate.turn != turn || oldDelegate.color != color;
}
