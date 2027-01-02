import 'package:apollo/chat/domain/approval_rules.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

/// The answers to a question of Hermes. Without [onChosen], none can be chosen.
class const ApprovalActions({
  required final List<ChatPromptAction> actions,
  required final ValueChanged<ChatPromptAction>? onChosen,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [for (final line in approvalLines(actions)) _buildLine(line)],
  );

  Widget _buildLine(List<ChatPromptAction> line) {
    if (line.length == 1) return _buildButton(line.first);

    return LayoutBuilder(
      builder: (context, constraints) {
        final fontSize = MediaQuery.textScalerOf(context)
            .scale(PromptActionButton.compactFontSize);
        if (constraints.maxWidth < fontSize * 17) {
          return Column(
            spacing: 8,
            children: [for (final action in line) _buildButton(action)],
          );
        }
        return IntrinsicHeight(
          child: Row(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final action in line)
                Expanded(child: _buildButton(action, compact: true)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildButton(ChatPromptAction action, {bool compact = false}) {
    final onChosen = this.onChosen;
    return PromptActionButton(
      key: ValueKey<String>('approval-action-${action.choice}'),
      label: action.label,
      style: action.style,
      compact: compact,
      onPressed: onChosen == null ? null : () => onChosen(action),
    );
  }
}
