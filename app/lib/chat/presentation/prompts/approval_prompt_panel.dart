import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/approval_rules.dart';
import 'package:apollo/chat/domain/approval_wording.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_controls.dart';
import 'package:apollo/chat/presentation/prompts/approval_actions.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

class const ApprovalPromptPanel({
  required final ChatApprovalPrompt approval,
  required final ChatPromptResponseHandler onRespond,
  required final bool isSubmitting,
  required final String? errorText,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final reason = approvalReason(approval);
    final deadline = approvalDeadline(approval);

    return Column(
      key: const ValueKey<String>('approval-prompt-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const IconHeader(
          icon: Icons.terminal_rounded,
          title: approvalQuestion,
          subtitle: 'terminal',
        ),
        const SizedBox(height: 10),
        CodeBox(text: visibleCommand(approval.command)),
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
        const SizedBox(height: 8),
        ApprovalActions(
          actions: approval.actions,
          onChosen: isSubmitting
              ? null
              : (action) => unawaited(
                  onRespond(
                    ChatApprovalDecisionResponse(
                      choice: action.choice,
                      label: action.label,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
