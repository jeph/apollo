import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/prompts/approval_prompt_panel.dart';
import 'package:apollo/chat/presentation/prompts/choice_picker_panel.dart';
import 'package:apollo/chat/presentation/prompts/model_picker_panel.dart';
import 'package:apollo/chat/presentation/prompts/question_prompt_panel.dart';
import 'package:apollo/chat/presentation/prompts/slash_confirm_panel.dart';
import 'package:material_ui/material_ui.dart';

typedef ChatPromptResponseHandler = Future<bool> Function(
  ChatPromptResponse response,
);

class const PromptPanel({
  required final ChatActivePrompt prompt,
  required final ChatPromptResponseHandler onRespond,

  /// How many prompts wait behind the [prompt].
  final int laterCount = 0,
  final ChatConnectionSnapshot connectionSnapshot =
      const ChatConnectionSnapshot.connected(),
  final bool isSubmitting = false,
  final String? errorText,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final disabled = isSubmitting || connectionSnapshot.isUnreachable;
    final content = switch (prompt.content) {
      final ChatQuestionPrompt question => QuestionPromptPanel(
        key: ValueKey<String>(prompt.promptId),
        question: question,
        isSubmitting: disabled,
        errorText: errorText,
        onRespond: onRespond,
      ),
      final ChatApprovalPrompt approval => ApprovalPromptPanel(
        key: ValueKey<String>(prompt.promptId),
        approval: approval,
        isSubmitting: disabled,
        errorText: errorText,
        onRespond: onRespond,
      ),
      final ChatModelPickerPrompt picker => ModelPickerPanel(
        key: ValueKey<String>(prompt.promptId),
        picker: picker,
        isSubmitting: disabled,
        errorText: errorText,
        onRespond: onRespond,
      ),
      final ChatChoicePickerPrompt picker => ChoicePickerPanel(
        key: ValueKey<String>(prompt.promptId),
        picker: picker,
        isSubmitting: disabled,
        errorText: errorText,
        onRespond: onRespond,
      ),
      final ChatSlashConfirmPrompt confirm => SlashConfirmPanel(
        key: ValueKey<String>(prompt.promptId),
        confirm: confirm,
        isSubmitting: disabled,
        errorText: errorText,
        onRespond: onRespond,
      ),
    };

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Material(
          key: const ValueKey<String>('prompt-panel'),
          color: colors.raise,
          shape: RoundedRectangleBorder(
            borderRadius: ApolloRadii.cardBorder,
            side: BorderSide(color: colors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (laterCount > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                    child: Text(
                      '$laterCount more after this',
                      style: ApolloTypography.caption(colors),
                    ),
                  ),
                content,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget? promptErrorText(BuildContext context, String? message) {
  if (message == null) return null;
  final colors = context.apolloColors;
  return Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
    child: Text(
      message,
      style: ApolloTypography.caption(colors).copyWith(color: colors.alert),
    ),
  );
}

class const PromptOptionRow({
  required final String label,
  required final bool selected,
  required final bool enabled,
  required final VoidCallback onTap,
  final TextStyle? labelStyle,
  final String? subtitle,
  final String? detail,
  final Widget? leading,
  final Widget? trailing,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final radius = BorderRadius.circular(20);
    final title = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          label,
          style:
              labelStyle ??
              ApolloTypography.body(colors)
                  .copyWith(height: 22 / 16, fontWeight: FontWeight.w500),
        ),
        if (subtitle case final subtitle?)
          Text(
            subtitle,
            style: ApolloTypography.caption(colors)
                .copyWith(color: colors.ink2),
          ),
      ],
    );
    final content = switch (detail) {
      null => title,
      final detail => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 2,
        children: [
          title,
          Text(
            detail,
            style: ApolloTypography.sectionLabel(colors).copyWith(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? colors.accent : colors.ink2,
            ),
          ),
        ],
      ),
    };
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Material(
        color: selected ? colors.wash : colors.popSunk,
        borderRadius: radius,
        child: ApolloInkWell(
          onTap: enabled ? onTap : null,
          borderRadius: radius,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Opacity(
              opacity: enabled ? 1 : 0.6,
              child: Row(
                spacing: 10,
                children: [
                  ?leading,
                  Expanded(child: content),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class const PromptHeader({
  required final String label,
  required final PromptHeaderButton dismissButton,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          const ApolloHermesDot(),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: ApolloTypography.sectionLabel(colors)
                  .copyWith(color: colors.ink2),
            ),
          ),
          dismissButton,
        ],
      ),
    );
  }
}

class const PromptHeaderButton({
  required final String label,
  required final VoidCallback? onTap,
  final String? semanticLabel,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel ?? label,
      child: ApolloInkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Opacity(
            opacity: onTap == null ? 0.45 : 1,
            child: Text(
              label,
              style: ApolloTypography.sectionLabel(colors)
                  .copyWith(fontWeight: FontWeight.w500, color: colors.ink2),
            ),
          ),
        ),
      ),
    );
  }
}

class const PromptActionButton({
  required final String label,
  required final ChatPromptActionStyle style,
  required final VoidCallback? onPressed,
  final bool compact = false,
  final bool quiet = false,
  super.key,
}) extends StatelessWidget {
  static const compactFontSize = 15.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final resolved = _resolveStyle(colors);
    final isDisabled = onPressed == null;

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: double.infinity,
        minHeight: resolved.height,
      ),
      child: Material(
        color: resolved.background,
        borderRadius: ApolloRadii.buttonBorder,
        child: ApolloInkWell(
          isButton: true,
          onTap: onPressed,
          borderRadius: ApolloRadii.buttonBorder,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 16,
              vertical: 8,
            ),
            child: Center(
              child: Opacity(
                opacity: isDisabled ? 0.45 : 1,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: resolved.textStyle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  ({Color background, double height, TextStyle textStyle}) _resolveStyle(
    ApolloColors colors,
  ) {
    if (quiet) {
      return (
        background: Colors.transparent,
        height: 46,
        textStyle: ApolloTypography.quietButtonLabel(colors.ink2),
      );
    }
    return switch (style) {
      ChatPromptActionStyle.primary => (
        background: colors.accent,
        height: 48,
        textStyle: ApolloTypography.buttonLabel(colors.accentInk)
            .copyWith(fontSize: 16),
      ),
      ChatPromptActionStyle.secondary => (
        background: colors.popSunk,
        height: 46,
        textStyle: ApolloTypography.buttonLabel(colors.ink).copyWith(
          fontSize: compact ? compactFontSize : 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      ChatPromptActionStyle.danger => (
        background: Colors.transparent,
        height: 40,
        textStyle: ApolloTypography.quietButtonLabel(colors.alert),
      ),
    };
  }
}
