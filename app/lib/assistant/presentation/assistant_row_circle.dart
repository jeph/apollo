import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

const double _halo = 5;
const double _stroke = 3;
const Color _news = Color(0xFFF5A3D7);

/// A round button of the assistant's row, with its rings and its dot around it.
class AssistantRowCircle extends StatelessWidget {
  const new({
    required this.label,
    required this.onTap,
    required this.child,
    this.selected = false,
    this.outlined = true,
    this.working = false,
    this.hasNews = false,
    this.tapHint,
    this.onRemove,
    super.key,
  });

  static const size = 52.0;

  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool selected;

  /// Whether there is something to outline while this is [selected].
  final bool outlined;
  final bool working;
  final bool hasNews;

  /// What a tap does where the [label] doesn't say so.
  final String? tapHint;
  final VoidCallback? onRemove;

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
        const CustomSemanticsAction(label: 'Remove from row'): ?onRemove,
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
                child: AmbientTickerMode(
                  child: _TurningRing(color: colors.accent),
                ),
              ),
            child,
            Material(
              type: MaterialType.transparency,
              child: ApolloInkWell(
                onTap: onTap,
                customBorder: const CircleBorder(),
                child: const SizedBox.expand(),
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
class AssistantRowFace extends StatelessWidget {
  const new({required this.child, this.color, super.key});

  final Color? color;
  final Widget child;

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

class _OutlinePainter extends CustomPainter {
  const new({required this.gap, required this.color});

  final Color gap;
  final Color color;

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

class _TurningRing extends StatefulWidget {
  const new({required this.color});

  final Color color;

  @override
  State<_TurningRing> createState() => _TurningRingState();
}

class _TurningRingState extends State<_TurningRing>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.reset();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _ArcPainter(_turn, widget.color)),
  );
}

class _ArcPainter extends CustomPainter {
  const new(this.turn, this.color) : super(repaint: turn);

  final Animation<double> turn;
  final Color color;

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
