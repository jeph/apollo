import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/shared/hover_label.dart';
import 'package:material_ui/material_ui.dart';

/// A button of the call. Android draws the same ones beside its own bubble.
class const AssistantCallButton({
  required final CallButton button,
  required final VoidCallback onTap,
  super.key,
}) extends StatelessWidget {
  static const size = 48.0;

  IconData get _icon => switch (button.gesture) {
    .toggleMute =>
      button.isOn ? Icons.mic_off_outlined : Icons.mic_none_rounded,
    .hangUp => Icons.call_end_rounded,
    _ => Icons.chat_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final (:gesture, :label, :isOn) = button;
    final color = isOn
        ? colors.accentInk
        : gesture == BubbleGesture.hangUp
        ? colors.alert
        : colors.accent;
    return Semantics(
      container: true,
      button: true,
      label: label,
      child: SizedBox.square(
        dimension: size,
        child: HoverLabel(
          label: label,
          child: Material(
            color: isOn ? colors.accent : colors.bg,
            shape: CircleBorder(
              side: isOn ? BorderSide.none : BorderSide(color: colors.ink2),
            ),
            child: ApolloInkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: ExcludeSemantics(
                child: Icon(_icon, size: 24, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
