import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps a text field apart from what surrounds it, for VoiceOver.
///
/// Flutter merges a field into its surroundings, and a Mac shows nothing inside
/// a text field. It also takes the keyboard away when the merging changes,
/// which happened when the composer became empty.
class const TextFieldSemantics({
  required final Widget child,

  /// A button over the end of the field. Inside the field, VoiceOver could not
  /// reach it. A click on it leaves the keyboard in the field.
  final Widget? action,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Semantics(container: isDesktop, child: child),
      if (action case final action?)
        PositionedDirectional(
          top: 0,
          bottom: 0,
          end: 0,
          child: TextFieldTapRegion(
            child: Center(widthFactor: 1, child: action),
          ),
        ),
    ],
  );
}
