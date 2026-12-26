import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

typedef ChoicePickerFact = ({String label, String value});

typedef ParsedChoicePickerHeader = ({
  String headerLabel,
  String title,
  List<ChoicePickerFact> facts,
  String? fallbackSubtitle,
});

final RegExp _markdownBoldPattern = RegExp(r'\*\*([^*]+)\*\*');
final RegExp _leadingSymbolPrefixPattern = RegExp(
  r'^[^\p{L}\p{N}/]+',
  unicode: true,
);
final RegExp _factLinePattern = RegExp(
  r'^\*\*([^:*]+?):?\*\*:?\s*`?([^`]+?)`?$',
);
final RegExp _pickOptionInstructionPattern = RegExp(
  r'^pick an option:?$',
  caseSensitive: false,
);

ParsedChoicePickerHeader parseChoicePickerHeader(
  ChatChoicePickerPrompt picker,
) {
  final cleanedTitle = _cleanChoicePickerTitle(picker.title);
  final headerLabel = picker.isOffer
      ? 'Hermes offers'
      : _deriveChoiceHeaderLabel(cleanedTitle);

  final facts = <ChoicePickerFact>[];
  final remainingLines = <String>[];
  for (final rawLine in (picker.subtitle ?? '').split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) {
      continue;
    }
    final match = _factLinePattern.firstMatch(line);
    if (match != null) {
      final label = match.group(1)!.trim();
      final value = match.group(2)!.trim();
      if (label.isNotEmpty && value.isNotEmpty) {
        facts.add((label: label, value: value));
        continue;
      }
    }
    if (facts.isNotEmpty && _pickOptionInstructionPattern.hasMatch(line)) {
      continue;
    }
    remainingLines.add(line);
  }

  return (
    headerLabel: headerLabel,
    title: cleanedTitle,
    facts: facts,
    fallbackSubtitle: remainingLines.isEmpty
        ? null
        : remainingLines.join('\n\n'),
  );
}

String _cleanChoicePickerTitle(String raw) {
  var text = raw.trim();
  text = text.replaceAllMapped(_markdownBoldPattern, (m) => m.group(1)!);
  final strippedPrefix = text.replaceFirst(_leadingSymbolPrefixPattern, '');
  if (strippedPrefix.isNotEmpty) {
    return strippedPrefix.trim();
  }
  return text;
}

String _deriveChoiceHeaderLabel(String title) {
  final words = title.split(RegExp(r'\s+'));
  final firstWord = words.first.replaceAll(
    RegExp(r'[^\p{L}\p{M}\p{N}/-]', unicode: true),
    '',
  );
  if (firstWord.isEmpty || firstWord.length > 18) {
    return 'Options';
  }
  return firstWord;
}

class const ChoicePickerPanel({
  required final ChatChoicePickerPrompt picker,
  required final ChatPromptResponseHandler onRespond,
  required final bool isSubmitting,
  required final String? errorText,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final parsed = parseChoicePickerHeader(picker);

    return Column(
      key: const ValueKey<String>('choice-picker-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PromptHeader(
          label: parsed.headerLabel,
          dismissButton: PromptHeaderButton(
            key: const ValueKey<String>('choice-picker-cancel-button'),
            label: picker.isOffer ? 'Not now' : 'Cancel',
            onTap: isSubmitting
                ? null
                : () => unawaited(onRespond(const ChatCancelPromptResponse())),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
          child: Text(
            parsed.title,
            style: ApolloTypography.title(colors).copyWith(
              fontSize: 19,
              height: 25 / 19,
              letterSpacing: -0.015 * 19,
            ),
          ),
        ),
        if (parsed.facts.isNotEmpty) ...[
          const SizedBox(height: 6),
          _ChoicePickerFactsRow(facts: parsed.facts),
        ],
        if (parsed.fallbackSubtitle != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ApolloMarkdownBody(
              data: parsed.fallbackSubtitle!,
              selectable: false,
            ),
          ),
        ],
        ?promptErrorText(context, errorText),
        for (final option in picker.choices) ...[
          const SizedBox(height: 8),
          PromptOptionRow(
            key: ValueKey<String>('choice-option-${option.value}'),
            label: option.label,
            detail: option.isCurrent ? 'Current' : null,
            selected: option.isCurrent,
            enabled: !isSubmitting,
            onTap: () =>
                unawaited(onRespond(ChatSingleChoiceResponse(option.value))),
          ),
        ],
      ],
    );
  }
}

class const _ChoicePickerFactsRow({required final List<ChoicePickerFact> facts})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final baseStyle = ApolloTypography.rowValue(colors)
        .copyWith(fontSize: 14, height: 20 / 14, color: colors.ink2);

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          for (final fact in facts)
            Text.rich(
              TextSpan(
                style: baseStyle,
                children: [
                  TextSpan(text: '${fact.label} '),
                  TextSpan(
                    text: fact.value,
                    style: baseStyle.copyWith(
                      fontWeight: FontWeight.w500,
                      color: colors.ink,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
