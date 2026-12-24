import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:flutter/widgets.dart';

/// A bubble that Android draws and Flutter places, so that it never trails
/// behind what is around it. It glows a little outside its [diameter].
class LivingBubble extends StatelessWidget {
  const new({required this.texture, required this.diameter, super.key});

  static const _bodyShare = 0.6;

  final int? texture;
  final double diameter;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: OverflowBox(
      minWidth: 0,
      minHeight: 0,
      maxWidth: double.infinity,
      maxHeight: double.infinity,
      child: SizedBox.square(
        dimension: diameter / _bodyShare,
        child: switch (texture) {
          final id? => Texture(textureId: id),
          null => null,
        },
      ),
    ),
  );
}

/// Lets its child fly in from [from], a place on the screen in logical pixels,
/// while the sheet around it still has to rise by the distance [slide] tells.
class BubbleFlight extends StatefulWidget {
  const new({
    required this.flight,
    required this.from,
    required this.slide,
    required this.slideDistance,
    required this.pinnedAt,
    required this.child,
    super.key,
  });

  final Animation<double> flight;
  final OrbPlace? from;
  final Animation<double> slide;
  final double Function() slideDistance;

  /// Keeps the child where it was at this distance while the sheet moves on.
  final double? Function() pinnedAt;
  final Widget child;

  @override
  State<BubbleFlight> createState() => _BubbleFlightState();
}

class _BubbleFlightState extends State<BubbleFlight> {
  /// Whether the bubble set off from above its seat. It then stays above it,
  /// because a rising keyboard would cover it otherwise.
  bool? _staysAbove;

  Offset _seat() {
    final box = context.findRenderObject()! as RenderBox;
    return box
        .localToGlobal(box.size.center(Offset.zero))
        .translate(0, -widget.slideDistance());
  }

  Offset _place(OrbPlace from, double across, double along) {
    final seat = _seat();
    final y = lerpDouble(from.centerY, seat.dy, along)!;
    final staysAbove = _staysAbove ??= from.centerY <= seat.dy + 1;
    return Offset(
      lerpDouble(from.centerX, seat.dx, across)!,
      staysAbove ? math.min(y, seat.dy) : y,
    ).translate(-seat.dx, -seat.dy - widget.slideDistance());
  }

  @override
  Widget build(BuildContext context) => Flow(
    clipBehavior: Clip.none,
    delegate: _FlightDelegate(
      flight: widget.flight,
      from: widget.from,
      place: _place,
      slide: widget.slide,
      slideDistance: widget.slideDistance,
      pinnedAt: widget.pinnedAt,
    ),
    children: [widget.child],
  );
}

class _FlightDelegate extends FlowDelegate {
  new({
    required this.flight,
    required this.from,
    required this.place,
    required Animation<double> slide,
    required this.slideDistance,
    required this.pinnedAt,
  }) : super(repaint: Listenable.merge([flight, slide]));

  static const _across = Cubic(0.3, 1.25, 0.5, 1);
  static const _along = Cubic(0.35, 1, 0.4, 1);

  final Animation<double> flight;
  final OrbPlace? from;

  /// Where the bubble is on its way, seen from where the sheet is now.
  final Offset Function(OrbPlace from, double across, double along) place;
  final double Function() slideDistance;
  final double? Function() pinnedAt;

  @override
  void paintChildren(FlowPaintingContext context) {
    if (pinnedAt() case final pinned?) {
      return context.paintChild(
        0,
        transform: Matrix4.translationValues(0, pinned - slideDistance(), 0),
      );
    }
    final from = this.from;
    if (from == null || flight.isCompleted) return context.paintChild(0);
    final along = _along.transform(flight.value);
    final offset = place(from, _across.transform(flight.value), along);
    final size = context.size;
    final scale = lerpDouble(from.diameter / size.width, 1, along)!;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(
        offset.dx + size.width / 2 * (1 - scale),
        offset.dy + size.height / 2 * (1 - scale),
        0,
      )..scaleByDouble(scale, scale, 1, 1),
    );
  }

  @override
  bool shouldRepaint(_FlightDelegate oldDelegate) => from != oldDelegate.from;
}
