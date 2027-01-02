import 'package:apollo/shared/desktop.dart';
import 'package:flutter/gestures.dart';

/// What drags things as a finger does, or null for everything. On a computer a
/// mouse needs its own rules, and two fingers on a trackpad scroll.
Set<PointerDeviceKind>? get fingers => isDesktop
    ? const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      }
    : null;

/// Drags something that also takes clicks.
final class MouseDragRecognizer() extends PanGestureRecognizer {
  this : super(supportedDevices: const {PointerDeviceKind.mouse});

  /// Flutter's own 2 pixels turn a click with a shaky hand into a drag.
  static const _slop = 5.0;

  Offset _start = Offset.zero;
  double _distance = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _start = event.position;
    _distance = 0;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    _distance = (event.position - _start).distance;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => _distance > _slop;
}
