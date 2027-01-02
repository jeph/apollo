import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Names a button by its [tooltip] for VoiceOver on the Mac.
///
/// Flutter passes tooltips on to TalkBack and to Windows, but the Mac would say
/// only "button".
class const TooltipName({
  required final String? tooltip,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      defaultTargetPlatform == TargetPlatform.macOS
      ? Semantics(label: tooltip, child: child)
      : child;
}
