import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/approval_wording.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

class ApprovalPromptPanel extends StatelessWidget {
  const new({
    required this.approval,
    required this.onRespond,
    this.isSubmitting = false,
    this.errorText,
    super.key,
  });

  final ChatApprovalPrompt approval;
  final ChatPromptResponseHandler onRespond;
  final bool isSubmitting;
  final String? errorText;

  Future<void> _submitAction(ChatApprovalAction action) async {
    if (isSubmitting) {
      return;
    }
    await onRespond(
      ChatApprovalDecisionResponse(choice: action.choice, label: action.label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final reason = approvalReason(approval);
    final deadline = approvalDeadline(approval);
    final actionGroups = _groupApprovalActions(approval.actions);

    return Column(
      key: const ValueKey<String>('approval-prompt-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _ApprovalHeader(),
        const SizedBox(height: 10),
        _ApprovalCommandBox(command: approval.command),
        if (reason != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text.rich(
              TextSpan(
                style: ApolloTypography.rowValue(colors).copyWith(
                  fontSize: 14.5,
                  height: 20 / 14.5,
                  color: colors.ink2,
                ),
                children: [
                  TextSpan(
                    text: '$approvalReasonLabel: ',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                  TextSpan(text: reason),
                ],
              ),
            ),
          ),
        ],
        if (deadline != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              deadline,
              style: ApolloTypography.rowValue(
                colors,
              ).copyWith(fontSize: 14.5, height: 20 / 14.5, color: colors.ink2),
            ),
          ),
        ],
        ?promptErrorText(context, errorText),
        for (final group in actionGroups) ...[
          const SizedBox(height: 8),
          _actionGroup(group),
        ],
      ],
    );
  }

  Widget _actionGroup(List<ChatApprovalAction> group) {
    if (group.length == 1) return _actionButton(group.first);

    return LayoutBuilder(
      builder: (context, constraints) {
        final fontSize = MediaQuery.textScalerOf(context)
            .scale(PromptActionButton.compactFontSize);
        if (constraints.maxWidth < fontSize * 17) {
          return Column(
            spacing: 8,
            children: [for (final action in group) _actionButton(action)],
          );
        }
        return IntrinsicHeight(
          child: Row(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final action in group)
                Expanded(child: _actionButton(action, compact: true)),
            ],
          ),
        );
      },
    );
  }

  Widget _actionButton(ChatApprovalAction action, {bool compact = false}) {
    return PromptActionButton(
      key: ValueKey<String>('approval-action-${action.choice}'),
      label: action.label,
      style: action.style,
      compact: compact,
      onPressed: isSubmitting ? null : () => unawaited(_submitAction(action)),
    );
  }
}

class _ApprovalHeader extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: colors.popSunk,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(Icons.terminal_rounded, size: 20, color: colors.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                approvalQuestion,
                style: ApolloTypography.body(colors).copyWith(
                  fontSize: 17,
                  height: 22 / 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'terminal',
                style: ApolloTypography.mono(colors).copyWith(
                  fontSize: 12.5,
                  height: 17 / 12.5,
                  color: colors.ink3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ApprovalCommandBox extends StatelessWidget {
  const new({required this.command});

  final String command;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.popSunk,
        borderRadius: BorderRadius.circular(18),
      ),
      child: SelectableText(
        command,
        style: ApolloTypography.mono(colors)
            .copyWith(fontSize: 13, height: 20 / 13, color: colors.ink),
      ),
    );
  }
}

List<List<ChatApprovalAction>> _groupApprovalActions(
  List<ChatApprovalAction> actions,
) {
  final groups = <List<ChatApprovalAction>>[];
  var index = 0;
  while (index < actions.length) {
    final current = actions[index];
    if (current.style == ChatPromptActionStyle.secondary &&
        index + 1 < actions.length &&
        actions[index + 1].style == ChatPromptActionStyle.secondary) {
      groups.add(<ChatApprovalAction>[current, actions[index + 1]]);
      index += 2;
      continue;
    }
    groups.add(<ChatApprovalAction>[current]);
    index += 1;
  }
  return groups;
}
