import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_controls.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:apollo/shared/text_field_semantics.dart';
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

class const QuestionPromptPanel({
  required final ChatQuestionPrompt question,
  required final ChatPromptResponseHandler onRespond,
  required final bool isSubmitting,
  required final String? errorText,
  super.key,
}) extends StatefulWidget {
  @override
  State<QuestionPromptPanel> createState() => _QuestionPromptPanelState();
}

class _QuestionPromptPanelState() extends State<QuestionPromptPanel> {
  final TextEditingController _textController = TextEditingController();
  final Set<int> _selectedIndices = <int>{};

  @override
  void initState() {
    super.initState();
    _textController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _toggleChoice(int index) {
    setState(() {
      if (!_selectedIndices.add(index)) {
        _selectedIndices.remove(index);
      }
    });
  }

  Future<void> _submitMultiChoices() async {
    if (_selectedIndices.isEmpty) {
      return;
    }
    final orderedChoices = <String>[
      for (var i = 0; i < widget.question.choices.length; i++)
        if (_selectedIndices.contains(i)) widget.question.choices[i].label,
    ];
    await widget.onRespond(ChatMultiChoiceResponse(orderedChoices));
  }

  Future<void> _submitFreeText() async {
    final trimmed = _textController.text.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final accepted = await widget.onRespond(ChatFreeTextResponse(trimmed));
    if (accepted && mounted) {
      _textController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final question = widget.question;
    final isMultiSelect = question.isMultipleChoice;

    return Column(
      key: const ValueKey<String>('question-prompt-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PromptHeader(
          label: 'Hermes asks',
          dismissButton: PromptHeaderButton(
            key: const ValueKey<String>('question-skip-button'),
            label: 'Skip',
            semanticLabel: 'Skip question',
            onTap: widget.isSubmitting
                ? null
                : () => unawaited(
                    widget.onRespond(const ChatSkipQuestionResponse()),
                  ),
          ),
        ),
        if (question.question.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Text(
              question.question,
              style: ApolloTypography.barTitle(colors)
                  .copyWith(fontSize: 17, height: 22 / 17),
            ),
          ),
        ],
        for (var i = 0; i < question.choices.length; i++) ...[
          const SizedBox(height: 8),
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
          PromptOptionRow(
            key: ValueKey<String>('question-choice-$i'),
            label: question.choices[i].label,
            leading: isMultiSelect
                ? _ChoiceCheckCircle(selected: _selectedIndices.contains(i))
                : null,
            selected: _selectedIndices.contains(i),
            enabled: !widget.isSubmitting,
            onTap: isMultiSelect
                ? () => _toggleChoice(i)
                : () => unawaited(
                    widget.onRespond(
                      ChatSingleChoiceResponse(question.choices[i].label),
                    ),
                  ),
          ),
        ],
        ?promptErrorText(context, widget.errorText),
        if (isMultiSelect) ...[
          const SizedBox(height: 8),
          PromptActionButton(
            key: const ValueKey<String>('question-multi-submit'),
            label: formatMultiSelectSubmitLabel(_selectedIndices.length),
            style: ChatPromptActionStyle.primary,
            onPressed: _selectedIndices.isEmpty || widget.isSubmitting
                ? null
                : () => unawaited(_submitMultiChoices()),
          ),
        ] else ...[
          const SizedBox(height: 8),
          _QuestionFreeTextField(
            controller: _textController,
            placeholder: question.choices.isEmpty
                ? 'Type your answer'
                : 'Or type your own answer',
            canSend:
                _textController.text.trim().isNotEmpty && !widget.isSubmitting,
            enabled: !widget.isSubmitting,
            onSubmit: () => unawaited(_submitFreeText()),
          ),
        ],
      ],
    );
  }
}

class const _ChoiceCheckCircle({required final bool selected})
    extends StatelessWidget {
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

class const _QuestionFreeTextField({
  required final TextEditingController controller,
  required final String placeholder,
  required final bool canSend,
  required final bool enabled,
  required final VoidCallback onSubmit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final style = ApolloTypography.body(colors);

    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      decoration: BoxDecoration(
        color: colors.popSunk,
        borderRadius: BorderRadius.circular(28),
      ),
      padding: const EdgeInsets.fromLTRB(14, 5, 5, 5),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: TextFieldSemantics(
                child: TextField(
                  key: const ValueKey<String>('question-free-text-input'),
                  controller: controller,
                  enabled: enabled,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: style,
                  textAlignVertical: TextAlignVertical.center,
                  decoration: borderlessInputDecoration(
                    context,
                    hint: placeholder,
                    style: style,
                    maintainHintSize: false,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledCircleButton(
            key: const ValueKey<String>('question-free-text-send'),
            label: 'Send answer',
            background: colors.accent,
            foreground: colors.accentInk,
            onPressed: canSend ? onSubmit : null,
            icon: FilledCircleButton.sendIcon,
          ),
        ],
      ),
    );
  }
}
