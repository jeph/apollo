import 'dart:ui' show lerpDouble;

import 'package:flutter/animation.dart';

/// How the bubble flies between the edge of the screen and its seat in the
/// sheet. `SheetOrb` has the same path for Android without Flutter.
final class BubblePath(double progress) {
  static const time = Duration(milliseconds: 350);
  static const _acrossCurve = Cubic(0.3, 1.25, 0.5, 1);
  static const _alongCurve = Cubic(0.35, 1, 0.4, 1);

  final double _across = _acrossCurve.transform(progress);
  final double _along = _alongCurve.transform(progress);

  double x(double from, double to) => lerpDouble(from, to, _across)!;
  double y(double from, double to) => lerpDouble(from, to, _along)!;
  double size(double from, double to) => lerpDouble(from, to, _along)!;
}
