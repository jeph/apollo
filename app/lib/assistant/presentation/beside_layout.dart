import 'package:flutter/widgets.dart';

/// Puts something next to Pip, as close to his height as the window allows.
final class BesideLayout({
  required final bool isOnRight,
  required final double middle,
  required final ValueChanged<Rect> onMoved,
  final bool isAsWideAsWindow = false,
  final VoidCallback? onTooHigh,
}) extends SingleChildLayoutDelegate {
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: isAsWideAsWindow ? constraints.maxWidth : 0,
        maxWidth: constraints.maxWidth,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final room = size.height - childSize.height;
    final place = Offset(
      isOnRight ? size.width - childSize.width : 0,
      room <= 0 ? 0 : (middle - childSize.height / 2).clamp(0, room),
    );
    final onTooHigh = this.onTooHigh;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (room < 0 && onTooHigh != null) return onTooHigh();
      onMoved(place & childSize);
    });
    return place;
  }

  @override
  bool shouldRelayout(BesideLayout old) =>
      old.isOnRight != isOnRight || old.middle != middle;
}
