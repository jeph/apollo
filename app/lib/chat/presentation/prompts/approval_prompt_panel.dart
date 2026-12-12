import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

String formatApprovalTimeoutDuration(int timeoutSeconds) {
  if (timeoutSeconds < 60) {
    return timeoutSeconds == 1 ? '1 second' : '$timeoutSeconds seconds';
  }
  final minutes = timeoutSeconds ~/ 60;
  final remainderSeconds = timeoutSeconds % 60;
  final minuteText = minutes == 1 ? '1 minute' : '$minutes minutes';
  if (remainderSeconds == 0) {
    return minuteText;
  }
  final secondText = remainderSeconds == 1
      ? '1 second'
      : '$remainderSeconds seconds';
  return '$minuteText $secondText';
}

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
    final trimmedReason = approval.reason?.trim();
    final hasReason = trimmedReason != null && trimmedReason.isNotEmpty;
    final timeoutSeconds = approval.timeoutSeconds;
    final hasTimeout = timeoutSeconds != null && timeoutSeconds > 0;
    final actionGroups = _groupApprovalActions(approval.actions);

    return Column(
      key: const ValueKey<String>('approval-prompt-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _ApprovalHeader(),
        const SizedBox(height: 10),
        _ApprovalCommandBox(command: approval.command),
        if (hasReason) ...[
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
                    text: 'Why it was flagged: ',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                  TextSpan(text: trimmedReason),
                ],
              ),
            ),
          ),
        ],
        if (hasTimeout) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              "It won't run unless you answer within "
              '${formatApprovalTimeoutDuration(timeoutSeconds)}.',
              style: ApolloTypography.rowValue(
                colors,
              ).copyWith(fontSize: 14.5, height: 20 / 14.5, color: colors.ink2),
            ),
          ),
        ],
        if (errorText != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              errorText!,
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.alert),
            ),
          ),
        ],
        for (final group in actionGroups) ...[
          const SizedBox(height: 10),
          if (group.length == 2)
            Row(
              children: [
                Expanded(
                  child: _ApprovalActionButton(
                    action: group[0],
                    compact: true,
                    isSubmitting: isSubmitting,
                    onSubmit: _submitAction,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ApprovalActionButton(
                    action: group[1],
                    compact: true,
                    isSubmitting: isSubmitting,
                    onSubmit: _submitAction,
                  ),
                ),
              ],
            )
          else
            _ApprovalActionButton(
              action: group.first,
              compact: false,
              isSubmitting: isSubmitting,
              onSubmit: _submitAction,
            ),
        ],
      ],
    );
  }
}

class _ApprovalActionButton extends StatelessWidget {
  const new({
    required this.action,
    required this.compact,
    required this.isSubmitting,
    required this.onSubmit,
  });

  final ChatApprovalAction action;
  final bool compact;
  final bool isSubmitting;
  final Future<void> Function(ChatApprovalAction action) onSubmit;

  @override
  Widget build(BuildContext context) {
    return PromptActionButton(
      key: ValueKey<String>('approval-action-${action.choice}'),
      label: action.label,
      style: action.style,
      compact: compact,
      onPressed: isSubmitting ? null : () => unawaited(onSubmit(action)),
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
                'Run this command?',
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
