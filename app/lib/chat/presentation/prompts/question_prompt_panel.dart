import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

String formatMultiSelectSubmitLabel(int selectedCount) {
  if (selectedCount <= 0) {
    return 'Send choices';
  }
  if (selectedCount == 1) {
    return 'Send 1 choice';
  }
  return 'Send $selectedCount choices';
}

class QuestionPromptPanel extends StatefulWidget {
  const new({
    required this.question,
    required this.onRespond,
    this.isSubmitting = false,
    this.errorText,
    super.key,
  });

  final ChatQuestionPrompt question;
  final ChatPromptResponseHandler onRespond;
  final bool isSubmitting;
  final String? errorText;

  @override
  State<QuestionPromptPanel> createState() => _QuestionPromptPanelState();
}

class _QuestionPromptPanelState extends State<QuestionPromptPanel> {
  final TextEditingController _textController = TextEditingController();
  final Set<int> _selectedIndices = <int>{};
  bool _hasNonBlankText = false;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_handleTextChanged);
  }

  @override
  void didUpdateWidget(covariant QuestionPromptPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.question != oldWidget.question) {
      _selectedIndices.clear();
      _textController.clear();
      _hasNonBlankText = false;
    }
  }

  @override
  void dispose() {
    _textController
      ..removeListener(_handleTextChanged)
      ..dispose();
    super.dispose();
  }

  void _handleTextChanged() {
    final nextHasText = _textController.text.trim().isNotEmpty;
    if (nextHasText != _hasNonBlankText) {
      setState(() => _hasNonBlankText = nextHasText);
    }
  }

  void _toggleChoice(int index) {
    if (widget.isSubmitting) {
      return;
    }
    setState(() {
      if (!_selectedIndices.add(index)) {
        _selectedIndices.remove(index);
      }
    });
  }

  Future<void> _submitSingleChoice(String label) async {
    if (widget.isSubmitting) {
      return;
    }
    await widget.onRespond(ChatSingleChoiceResponse(label));
  }

  Future<void> _submitMultiChoices() async {
    if (widget.isSubmitting || _selectedIndices.isEmpty) {
      return;
    }
    final orderedChoices = <String>[
      for (var i = 0; i < widget.question.choices.length; i++)
        if (_selectedIndices.contains(i)) widget.question.choices[i].label,
    ];
    if (orderedChoices.isEmpty) {
      return;
    }
    await widget.onRespond(ChatMultiChoiceResponse(orderedChoices));
  }

  Future<void> _submitFreeText() async {
    if (widget.isSubmitting || !_hasNonBlankText) {
      return;
    }
    final trimmed = _textController.text.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final accepted = await widget.onRespond(ChatFreeTextResponse(trimmed));
    if (accepted && mounted) {
      _textController.clear();
    }
  }

  Future<void> _submitSkip() async {
    if (widget.isSubmitting) {
      return;
    }
    await widget.onRespond(const ChatSkipQuestionResponse());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final question = widget.question;
    final isMultiSelect = question.multiSelect && question.choices.isNotEmpty;
    final showFreeText = !isMultiSelect && question.allowFreeText;

    return Column(
      key: const ValueKey<String>('question-prompt-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _QuestionHeader(
          allowSkip: question.allowSkip,
          isSubmitting: widget.isSubmitting,
          onSkip: () => unawaited(_submitSkip()),
        ),
        if (question.question.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Text(
              question.question,
              style: ApolloTypography.body(colors).copyWith(
                fontSize: 19,
                height: 25 / 19,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.015 * 19,
              ),
            ),
          ),
        ],
        for (var i = 0; i < question.choices.length; i++) ...[
          const SizedBox(height: 10),
          if (question.choices[i].recommended) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
              child: Text(
                'Recommended',
                style: ApolloTypography.caption(
                  colors,
                ).copyWith(fontWeight: FontWeight.w600, color: colors.accent),
              ),
            ),
          ],
          _QuestionChoiceRow(
            key: ValueKey<String>('question-choice-$i'),
            label: question.choices[i].label,
            multiSelect: isMultiSelect,
            selected: isMultiSelect && _selectedIndices.contains(i),
            enabled: !widget.isSubmitting,
            onTap: isMultiSelect
                ? () => _toggleChoice(i)
                : () =>
                      unawaited(_submitSingleChoice(question.choices[i].label)),
          ),
        ],
        if (widget.errorText != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              widget.errorText!,
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.alert),
            ),
          ),
        ],
        if (isMultiSelect) ...[
          const SizedBox(height: 10),
          PromptActionButton(
            key: const ValueKey<String>('question-multi-submit'),
            label: formatMultiSelectSubmitLabel(_selectedIndices.length),
            style: ChatPromptActionStyle.primary,
            onPressed: _selectedIndices.isEmpty || widget.isSubmitting
                ? null
                : () => unawaited(_submitMultiChoices()),
          ),
        ] else if (showFreeText) ...[
          const SizedBox(height: 10),
          _QuestionFreeTextField(
            controller: _textController,
            placeholder: question.choices.isEmpty
                ? 'Type your answer'
                : 'Or type your own answer',
            canSend: _hasNonBlankText && !widget.isSubmitting,
            enabled: !widget.isSubmitting,
            onSubmit: () => unawaited(_submitFreeText()),
          ),
        ],
      ],
    );
  }
}

class _QuestionHeader extends StatelessWidget {
  const new({
    required this.allowSkip,
    required this.isSubmitting,
    required this.onSkip,
  });

  final bool allowSkip;
  final bool isSubmitting;
  final VoidCallback onSkip;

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
              'Hermes asks',
              style: ApolloTypography.sectionLabel(colors)
                  .copyWith(color: colors.ink2),
            ),
          ),
          if (allowSkip)
            Semantics(
              button: true,
              enabled: !isSubmitting,
              label: 'Skip question',
              child: InkWell(
                key: const ValueKey<String>('question-skip-button'),
                onTap: isSubmitting ? null : onSkip,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Opacity(
                    opacity: isSubmitting ? 0.45 : 1,
                    child: Text(
                      'Skip',
                      style: ApolloTypography.sectionLabel(colors).copyWith(
                        fontWeight: FontWeight.w500,
                        color: colors.ink2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuestionChoiceRow extends StatelessWidget {
  const new({
    required this.label,
    required this.multiSelect,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool multiSelect;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final background = selected ? colors.wash : colors.popSunk;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(25),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(25),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              child: Opacity(
                opacity: enabled ? 1 : 0.6,
                child: Row(
                  children: [
                    if (multiSelect) ...[
                      _ChoiceCheckCircle(selected: selected),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        textAlign: TextAlign.left,
                        style: ApolloTypography.body(colors).copyWith(
                          fontSize: 16,
                          height: 22 / 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceCheckCircle extends StatelessWidget {
  const new({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: selected ? colors.accent : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.accent : colors.line2,
          width: 1.5,
        ),
      ),
      alignment: Alignment.center,
      child: selected
          ? Icon(Icons.check_rounded, size: 14, color: colors.accentInk)
          : null,
    );
  }
}

class _QuestionFreeTextField extends StatelessWidget {
  const new({
    required this.controller,
    required this.placeholder,
    required this.canSend,
    required this.enabled,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final String placeholder;
  final bool canSend;
  final bool enabled;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final buttonBackground = canSend ? colors.accent : colors.line2;
    final buttonForeground = canSend ? colors.accentInk : colors.ink3;

    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      decoration: BoxDecoration(
        color: colors.popSunk,
        borderRadius: BorderRadius.circular(28),
      ),
      padding: const EdgeInsets.fromLTRB(18, 5, 5, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: TextField(
                key: const ValueKey<String>('question-free-text-input'),
                controller: controller,
                enabled: enabled,
                minLines: 1,
                maxLines: 4,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                style: ApolloTypography.body(colors),
                cursorColor: colors.accent,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: placeholder,
                  hintStyle: ApolloTypography.body(colors)
                      .copyWith(color: colors.ink3),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'Send answer',
            child: Semantics(
              button: true,
              enabled: canSend,
              label: 'Send answer',
              child: SizedBox(
                width: 40,
                height: 40,
                child: Material(
                  color: buttonBackground,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const ValueKey<String>('question-free-text-send'),
                    onTap: canSend ? onSubmit : null,
                    customBorder: const CircleBorder(),
                    child: Center(
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        size: 20,
                        color: buttonForeground,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
