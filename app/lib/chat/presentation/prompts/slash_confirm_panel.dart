import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

const _slashConfirmCancelChoice = 'cancel';

final RegExp _confirmHeadingLinePattern = RegExp(
  r'^[^\w/]*\*{0,2}confirm\s+/[^\n]*\*{0,2}$',
  caseSensitive: false,
);

String formatSlashConfirmTitle(String rawTitle) {
  final trimmed = rawTitle.trim();
  if (trimmed.isEmpty) {
    return 'Confirm';
  }
  if (trimmed.startsWith('/')) {
    return 'Confirm $trimmed';
  }
  return trimmed;
}

String formatSlashConfirmMessageBody(String rawMessage) {
  final lines = rawMessage.trim().split('\n');
  if (lines.length > 1 &&
      _confirmHeadingLinePattern.hasMatch(lines.first.trim())) {
    return lines.skip(1).join('\n').trim();
  }
  return rawMessage.trim();
}

bool _isCommandConfirmTitle(String rawTitle) {
  final trimmed = rawTitle.trim();
  return trimmed.startsWith('/') ||
      trimmed.toLowerCase().startsWith('confirm /');
}

class SlashConfirmPanel extends StatelessWidget {
  const new({
    required this.confirm,
    required this.onRespond,
    this.isSubmitting = false,
    this.errorText,
    super.key,
  });

  final ChatSlashConfirmPrompt confirm;
  final ChatPromptResponseHandler onRespond;
  final bool isSubmitting;
  final String? errorText;

  Future<void> _submitAction(ChatSlashConfirmAction action) async {
    if (isSubmitting) {
      return;
    }
    if (action.choice.trim().toLowerCase() == _slashConfirmCancelChoice) {
      await onRespond(const ChatCancelPromptResponse());
      return;
    }
    await onRespond(ChatSlashConfirmDecisionResponse(action.choice));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final displayTitle = formatSlashConfirmTitle(confirm.title);
    final isCommand = _isCommandConfirmTitle(confirm.title);
    final bodyMessage = formatSlashConfirmMessageBody(confirm.message);

    return Column(
      key: const ValueKey<String>('slash-confirm-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SlashConfirmHeader(
          title: displayTitle,
          subtitle: isCommand ? 'command' : null,
        ),
        if (bodyMessage.isNotEmpty) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ApolloMarkdownBody(data: bodyMessage, selectable: false),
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
        for (final action in confirm.actions) ...[
          const SizedBox(height: 10),
          PromptActionButton(
            key: ValueKey<String>('slash-confirm-action-${action.choice}'),
            label: action.label,
            style: action.style,
            quiet:
                action.choice.trim().toLowerCase() == _slashConfirmCancelChoice,
            onPressed: isSubmitting
                ? null
                : () => unawaited(_submitAction(action)),
          ),
        ],
      ],
    );
  }
}

class _SlashConfirmHeader extends StatelessWidget {
  const new({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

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
          child: Icon(Icons.warning_amber_rounded, size: 20, color: colors.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: ApolloTypography.body(colors).copyWith(
                  fontSize: 17,
                  height: 22 / 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: ApolloTypography.mono(colors).copyWith(
                    fontSize: 12.5,
                    height: 16 / 12.5,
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
