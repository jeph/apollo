import 'dart:math' as math;

import 'package:apollo/assistant/data/bubble_path.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:flutter/widgets.dart';

/// The bubble in the sheet, as the app draws it: the one that `lives`, and the
/// one that stands in for it under the user's pointer.
typedef BubblePictures = ({Widget lives, Widget dragged});

/// A bubble that Flutter places, so that it never trails behind what is around
/// it. It glows a little outside its [diameter], where also a hat can be.
class const LivingBubble({
  /// Drawn by the platform.
  required final int? texture,
  required final double diameter,

  /// Drawn by the app, and as large as it likes.
  final Widget? picture,
  super.key,
}) extends StatelessWidget {
  /// How much larger the texture is. `OrbTile`, which draws it, has the same.
  static const _roomForHat = 2.1875;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: OverflowBox(
      minWidth: 0,
      minHeight: 0,
      maxWidth: double.infinity,
      maxHeight: double.infinity,
      child:
          picture ??
          SizedBox.square(
            dimension: diameter * _roomForHat,
            child: switch (texture) {
              final id? => Texture(textureId: id),
              null => null,
            },
          ),
    ),
  );
}

/// The bubble at a [place] in the view, in physical pixels, whatever the sheet
/// around it does. It has to be in a [Stack] that covers the view.
class const HeldBubble({
  required final int? texture,
  required final OrbPlace place,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final diameter = place.diameter / ratio;
    return Positioned(
      left: place.centerX / ratio - diameter / 2,
      top: place.centerY / ratio - diameter / 2,
      width: diameter,
      height: diameter,
      child: LivingBubble(texture: texture, diameter: diameter),
    );
  }
}

/// Lets its child fly in from [from], a place in the view in logical pixels,
/// while the sheet around it still has to rise by the distance [slide] tells.
class const BubbleFlight({
  required final Animation<double> flight,
  required final OrbPlace? from,
  required final Animation<double> slide,
  required final double Function() slideDistance,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<BubbleFlight> createState() => _BubbleFlightState();
}

class _BubbleFlightState() extends State<BubbleFlight> {
  /// Whether the bubble set off from above its seat. It then stays above it,
  /// because a rising keyboard would cover it otherwise.
  bool? _staysAbove;

  Offset _seat() {
    final box = context.findRenderObject()! as RenderBox;
    return box
        .localToGlobal(box.size.center(Offset.zero))
        .translate(0, -widget.slideDistance());
  }

  Offset _place(OrbPlace from, BubblePath path) {
    final seat = _seat();
    final y = path.y(from.centerY, seat.dy);
    final staysAbove = _staysAbove ??= from.centerY <= seat.dy + 1;
    return Offset(
      path.x(from.centerX, seat.dx),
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
    ),
    children: [widget.child],
  );
}

class _FlightDelegate({
  required final Animation<double> flight,
  required final OrbPlace? from,

  /// Where the bubble is on its way, seen from where the sheet is now.
  required final Offset Function(OrbPlace from, BubblePath path) place,
  required Animation<double> slide,
}) extends FlowDelegate {
  this : super(repaint: Listenable.merge([flight, slide]));

  @override
  void paintChildren(FlowPaintingContext context) {
    final from = this.from;
    if (from == null || flight.isCompleted) return context.paintChild(0);
    final path = BubblePath(flight.value);
    final offset = place(from, path);
    final size = context.size;
    final scale = path.size(from.diameter / size.width, 1);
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
