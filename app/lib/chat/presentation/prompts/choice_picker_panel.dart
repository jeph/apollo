import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

@immutable
final class ChoicePickerFact {
  const new({required this.label, required this.value});

  final String label;
  final String value;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChoicePickerFact &&
            other.label == label &&
            other.value == value);
  }

  @override
  int get hashCode => Object.hash(label, value);
}

@immutable
final class ParsedChoicePickerHeader {
  new({
    required this.headerLabel,
    required this.title,
    List<ChoicePickerFact> facts = const [],
    this.fallbackSubtitle,
  }) : facts = List<ChoicePickerFact>.unmodifiable(facts);

  final String headerLabel;
  final String title;
  final List<ChoicePickerFact> facts;
  final String? fallbackSubtitle;
}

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

  final rawSubtitle = picker.subtitle?.trim();
  if (rawSubtitle == null || rawSubtitle.isEmpty) {
    return ParsedChoicePickerHeader(
      headerLabel: headerLabel,
      title: cleanedTitle,
    );
  }

  final facts = <ChoicePickerFact>[];
  final remainingLines = <String>[];
  for (final rawLine in rawSubtitle.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) {
      continue;
    }
    final match = _factLinePattern.firstMatch(line);
    if (match != null) {
      final label = match.group(1)!.trim();
      final value = match.group(2)!.trim();
      if (label.isNotEmpty && value.isNotEmpty) {
        facts.add(ChoicePickerFact(label: label, value: value));
        continue;
      }
    }
    if (facts.isNotEmpty && _pickOptionInstructionPattern.hasMatch(line)) {
      continue;
    }
    remainingLines.add(line);
  }

  return ParsedChoicePickerHeader(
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
  if (words.isEmpty || words.first.isEmpty) {
    return 'Options';
  }
  final firstWord = words.first.replaceAll(
    RegExp(r'[^\p{L}\p{M}\p{N}/-]', unicode: true),
    '',
  );
  if (firstWord.isEmpty || firstWord.length > 18) {
    return 'Options';
  }
  return firstWord;
}

class ChoicePickerPanel extends StatelessWidget {
  const new({
    required this.picker,
    required this.onRespond,
    this.isSubmitting = false,
    this.errorText,
    super.key,
  });

  final ChatChoicePickerPrompt picker;
  final ChatPromptResponseHandler onRespond;
  final bool isSubmitting;
  final String? errorText;

  Future<void> _selectChoice(ChatChoicePickerOption option) async {
    if (isSubmitting) {
      return;
    }
    await onRespond(ChatChoiceSelectionResponse(option.value));
  }

  Future<void> _cancel() async {
    if (isSubmitting) {
      return;
    }
    await onRespond(const ChatCancelPromptResponse());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final parsed = parseChoicePickerHeader(picker);
    final dismissLabel = picker.isOffer ? 'Not now' : 'Cancel';

    return Column(
      key: const ValueKey<String>('choice-picker-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ChoicePickerHeader(
          label: parsed.headerLabel,
          allowCancel: picker.allowCancel,
          dismissLabel: dismissLabel,
          isSubmitting: isSubmitting,
          onCancel: () => unawaited(_cancel()),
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
        for (final option in picker.choices) ...[
          const SizedBox(height: 10),
          _ChoiceOptionRow(
            key: ValueKey<String>('choice-option-${option.value}'),
            option: option,
            enabled: !isSubmitting,
            onTap: () => unawaited(_selectChoice(option)),
          ),
        ],
      ],
    );
  }
}

class _ChoicePickerHeader extends StatelessWidget {
  const new({
    required this.label,
    required this.allowCancel,
    required this.dismissLabel,
    required this.isSubmitting,
    required this.onCancel,
  });

  final String label;
  final bool allowCancel;
  final String dismissLabel;
  final bool isSubmitting;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          const ApolloHermesDot(connected: true),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: ApolloTypography.sectionLabel(colors)
                  .copyWith(color: colors.ink2),
            ),
          ),
          if (allowCancel)
            PromptHeaderButton(
              key: const ValueKey<String>('choice-picker-cancel-button'),
              label: dismissLabel,
              onTap: isSubmitting ? null : onCancel,
            ),
        ],
      ),
    );
  }
}

class _ChoicePickerFactsRow extends StatelessWidget {
  const new({required this.facts});

  final List<ChoicePickerFact> facts;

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

class _ChoiceOptionRow extends StatelessWidget {
  const new({
    required this.option,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final ChatChoicePickerOption option;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;

    return PromptOptionRow(
      selected: option.isCurrent,
      enabled: enabled,
      onTap: onTap,
      children: [
        Expanded(
          child: Text(
            option.label,
            textAlign: TextAlign.left,
            style: ApolloTypography.body(colors).copyWith(
              fontSize: 16,
              height: 22 / 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (option.isCurrent) ...[
          const SizedBox(width: 12),
          Text(
            'Current',
            style: ApolloTypography.sectionLabel(colors)
                .copyWith(fontWeight: FontWeight.w600, color: colors.accent),
          ),
        ],
      ],
    );
  }
}
