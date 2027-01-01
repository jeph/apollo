import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:material_ui/material_ui.dart';

/// A button of the call in the assistant's row. The platform draws the same
/// ones beside its own bubble.
class const AssistantCallButton({
  required final String label,
  required final IconData icon,
  required final VoidCallback onTap,
  final bool isOn = false,
  final bool isAlert = false,
  super.key,
}) extends StatelessWidget {
  static const size = 48.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final color = isOn
        ? colors.accentInk
        : isAlert
        ? colors.alert
        : colors.accent;
    return Semantics(
      container: true,
      button: true,
      label: label,
      child: SizedBox.square(
        dimension: size,
        child: Material(
          color: isOn ? colors.accent : colors.bg,
          shape: CircleBorder(
            side: isOn ? BorderSide.none : BorderSide(color: colors.ink2),
          ),
          child: ApolloInkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: ExcludeSemantics(child: Icon(icon, size: 24, color: color)),
          ),
        ),
      ),
    );
  }
}
