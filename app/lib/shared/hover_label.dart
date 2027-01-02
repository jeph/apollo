import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [label] above a button while a mouse points at it, on a computer. It
/// says nothing to screen readers, which already know the label.
class const HoverLabel({
  required final String label,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => isDesktop
      ? Tooltip(
          message: label,
          excludeFromSemantics: true,
          preferBelow: false,
          triggerMode: TooltipTriggerMode.manual,
          child: child,
        )
      : child;
}
