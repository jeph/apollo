import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/prompts/approval_prompt_panel.dart';
import 'package:apollo/chat/presentation/prompts/question_prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

typedef ChatPromptResponseHandler = Future<bool> Function(
  ChatPromptResponse response,
);

class PromptPanel extends StatelessWidget {
  const new({
    required this.prompt,
    required this.onRespond,
    this.isSubmitting = false,
    this.errorText,
    this.maxHeight,
    super.key,
  });

  final ChatActivePrompt prompt;
  final ChatPromptResponseHandler onRespond;
  final bool isSubmitting;
  final String? errorText;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final mediaQuery = MediaQuery.of(context);
    final usableHeight = math.max<double>(
      0,
      mediaQuery.size.height -
          mediaQuery.viewInsets.bottom -
          mediaQuery.padding.vertical,
    );
    final resolvedMaxHeight =
        maxHeight ?? math.max<double>(200, usableHeight * 0.68);

    final content = switch (prompt.kind) {
      ChatPromptKind.question => switch (prompt.question) {
        final question? => QuestionPromptPanel(
          key: ValueKey<String>(prompt.promptId),
          question: question,
          isSubmitting: isSubmitting,
          errorText: errorText,
          onRespond: onRespond,
        ),
        null => null,
      },
      ChatPromptKind.approval => switch (prompt.approval) {
        final approval? => ApprovalPromptPanel(
          key: ValueKey<String>(prompt.promptId),
          approval: approval,
          isSubmitting: isSubmitting,
          errorText: errorText,
          onRespond: onRespond,
        ),
        null => null,
      },
    };
    if (content == null) {
      return const SizedBox.shrink();
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: resolvedMaxHeight),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Material(
            key: const ValueKey<String>('prompt-panel'),
            color: colors.raise,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(34),
              side: BorderSide(color: colors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

class PromptActionButton extends StatelessWidget {
  const new({
    required this.label,
    required this.style,
    required this.onPressed,
    this.compact = false,
    super.key,
  });

  final String label;
  final ChatPromptActionStyle style;
  final VoidCallback? onPressed;
  final bool compact;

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
        child: InkWell(
          onTap: onPressed,
          borderRadius: ApolloRadii.buttonBorder,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 14 : 20,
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
    return switch (style) {
      ChatPromptActionStyle.primary => (
        background: colors.accent,
        height: 52,
        textStyle: ApolloTypography.buttonLabel(colors.accentInk)
            .copyWith(fontSize: 16),
      ),
      ChatPromptActionStyle.secondary => (
        background: colors.popSunk,
        height: 46,
        textStyle: ApolloTypography.buttonLabel(colors.ink)
            .copyWith(fontSize: compact ? 15 : 16, fontWeight: FontWeight.w600),
      ),
      ChatPromptActionStyle.danger => (
        background: Colors.transparent,
        height: 40,
        textStyle: ApolloTypography.quietButtonLabel(colors.alert),
      ),
    };
  }
}
