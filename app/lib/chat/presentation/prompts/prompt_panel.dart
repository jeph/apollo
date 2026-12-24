import 'dart:async';
import 'dart:math' as math;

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

class PromptPanel extends StatefulWidget {
  const new({
    required this.prompt,
    required this.onRespond,
    this.laterCount = 0,
    this.connectionSnapshot = const ChatConnectionSnapshot.connected(),
    this.isSubmitting = false,
    this.errorText,
    this.maxHeight,
    super.key,
  });

  final ChatActivePrompt prompt;

  /// How many prompts wait behind the [prompt].
  final int laterCount;
  final ChatPromptResponseHandler onRespond;
  final ChatConnectionSnapshot connectionSnapshot;
  final bool isSubmitting;
  final String? errorText;
  final double? maxHeight;

  @override
  State<PromptPanel> createState() => _PromptPanelState();
}

class _PromptPanelState extends State<PromptPanel> {
  /// Long enough that a tap meant for the prompt before can't answer this one.
  static const _pause = Duration(seconds: 1);

  Timer? _pauseTimer;

  @override
  void didUpdateWidget(PromptPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.prompt.promptId == oldWidget.prompt.promptId) return;
    _pauseTimer?.cancel();
    _pauseTimer = Timer(_pause, () => setState(() => _pauseTimer = null));
  }

  @override
  void dispose() {
    _pauseTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PromptPanel(
      :prompt,
      :laterCount,
      :onRespond,
      :connectionSnapshot,
      :isSubmitting,
      :errorText,
      :maxHeight,
    ) = widget;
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

    final disabled =
        isSubmitting || connectionSnapshot.isUnreachable || _pauseTimer != null;
    final content = switch (prompt.kind) {
      ChatPromptKind.question => switch (prompt.question) {
        final question? => QuestionPromptPanel(
          key: ValueKey<String>(prompt.promptId),
          question: question,
          isSubmitting: disabled,
          errorText: errorText,
          onRespond: onRespond,
        ),
        null => null,
      },
      ChatPromptKind.approval => switch (prompt.approval) {
        final approval? => ApprovalPromptPanel(
          key: ValueKey<String>(prompt.promptId),
          approval: approval,
          isSubmitting: disabled,
          errorText: errorText,
          onRespond: onRespond,
        ),
        null => null,
      },
      ChatPromptKind.modelPicker => switch (prompt.modelPicker) {
        final picker? => ModelPickerPanel(
          key: ValueKey<String>(prompt.promptId),
          picker: picker,
          isSubmitting: disabled,
          errorText: errorText,
          onRespond: onRespond,
        ),
        null => null,
      },
      ChatPromptKind.choicePicker => switch (prompt.choicePicker) {
        final picker? => ChoicePickerPanel(
          key: ValueKey<String>(prompt.promptId),
          picker: picker,
          isSubmitting: disabled,
          errorText: errorText,
          onRespond: onRespond,
        ),
        null => null,
      },
      ChatPromptKind.slashConfirm => switch (prompt.slashConfirm) {
        final confirm? => SlashConfirmPanel(
          key: ValueKey<String>(prompt.promptId),
          confirm: confirm,
          isSubmitting: disabled,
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

InputDecoration promptInputDecoration(
  BuildContext context, {
  required String hint,
  required TextStyle style,
}) => InputDecoration(
  isDense: true,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
  visualDensity: VisualDensity.standard,
  contentPadding: EdgeInsets.zero,
  hintText: hint,
  hintStyle: style.copyWith(color: context.apolloColors.ink3),
  maintainHintSize: false,
);

class PromptOptionRow extends StatelessWidget {
  const new({
    required this.selected,
    required this.enabled,
    required this.onTap,
    required this.label,
    this.detail,
    this.leading,
    this.trailing,
    super.key,
  });

  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final Widget label;
  final Widget? detail;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final radius = BorderRadius.circular(20);
    final content = switch (detail) {
      null => label,
      final detail => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 2,
        children: [label, detail],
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

class PromptHeaderButton extends StatelessWidget {
  const new({
    required this.label,
    required this.onTap,
    this.semanticLabel,
    super.key,
  });

  final String label;
  final String? semanticLabel;
  final VoidCallback? onTap;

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

class PromptActionButton extends StatelessWidget {
  const new({
    required this.label,
    required this.style,
    required this.onPressed,
    this.compact = false,
    this.quiet = false,
    super.key,
  });

  final String label;
  final ChatPromptActionStyle style;
  final VoidCallback? onPressed;
  final bool compact;
  final bool quiet;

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
