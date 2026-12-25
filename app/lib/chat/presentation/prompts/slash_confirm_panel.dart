import 'dart:async';

import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_controls.dart';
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

class SlashConfirmPanel extends StatelessWidget {
  const new({
    required this.confirm,
    required this.onRespond,
    required this.isSubmitting,
    required this.errorText,
    super.key,
  });

  final ChatSlashConfirmPrompt confirm;
  final ChatPromptResponseHandler onRespond;
  final bool isSubmitting;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final displayTitle = formatSlashConfirmTitle(confirm.title);
    final isCommand = displayTitle.toLowerCase().startsWith('confirm /');
    final bodyMessage = formatSlashConfirmMessageBody(confirm.message);

    return Column(
      key: const ValueKey<String>('slash-confirm-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IconHeader(
          icon: Icons.warning_amber_rounded,
          title: displayTitle,
          subtitle: isCommand ? 'command' : null,
          subtitleHeight: 16,
        ),
        if (bodyMessage.isNotEmpty) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ApolloMarkdownBody(data: bodyMessage, selectable: false),
          ),
        ],
        ?promptErrorText(context, errorText),
        for (final action in confirm.actions) ...[
          const SizedBox(height: 10),
          PromptActionButton(
            key: ValueKey<String>('slash-confirm-action-${action.choice}'),
            label: action.label,
            style: action.style,
            quiet: action.choice == _slashConfirmCancelChoice,
            onPressed: isSubmitting
                ? null
                : () => unawaited(
                    onRespond(ChatSingleChoiceResponse(action.choice)),
                  ),
          ),
        ],
      ],
    );
  }
}
