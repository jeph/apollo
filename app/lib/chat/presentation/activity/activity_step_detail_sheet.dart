import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/clipboard_copy_feedback.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

const IconData defaultActivityStepIcon = Icons.auto_awesome_rounded;

IconData activityStepIconDataForKind(ActivityStepIconKind kind) {
  return switch (kind) {
    ActivityStepIconKind.thought => defaultActivityStepIcon,
    ActivityStepIconKind.search => Icons.search_rounded,
    ActivityStepIconKind.web => Icons.language_rounded,
    ActivityStepIconKind.calendar => Icons.calendar_today_rounded,
    ActivityStepIconKind.terminal => Icons.terminal_rounded,
    ActivityStepIconKind.file => Icons.description_outlined,
    ActivityStepIconKind.memory => Icons.psychology_alt_outlined,
    ActivityStepIconKind.image => Icons.image_outlined,
    ActivityStepIconKind.screen => Icons.center_focus_weak_rounded,
    ActivityStepIconKind.question => Icons.help_outline_rounded,
    ActivityStepIconKind.tool => Icons.build_outlined,
  };
}

IconData activityStepIconData(ActivityStep step) {
  return activityStepIconDataForKind(resolveActivityStepIconKind(step));
}

IconData activityStepIconDataFor(ActivityStep? step) {
  return step == null ? defaultActivityStepIcon : activityStepIconData(step);
}

Future<void> showActivityStepDetailSheet(
  BuildContext context, {
  required ValueListenable<ActivityStep> step,
}) {
  final colors = context.apolloColors;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: colors.scrim,
    elevation: 0,
    builder: (sheetContext) => ActivityStepDetailSheet(step: step),
  );
}

class ActivityStepDetailSheet extends StatefulWidget {
  const new({required this.step, super.key});

  final ValueListenable<ActivityStep> step;

  @override
  State<ActivityStepDetailSheet> createState() =>
      _ActivityStepDetailSheetState();
}

class _ActivityStepDetailSheetState extends State<ActivityStepDetailSheet>
    with ClipboardCopyFeedbackMixin {
  static const _followThreshold = 24.0;

  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.step.addListener(_onStepChanged);
  }

  @override
  void didUpdateWidget(covariant ActivityStepDetailSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.step != widget.step) {
      oldWidget.step.removeListener(_onStepChanged);
      widget.step.addListener(_onStepChanged);
    }
  }

  @override
  void dispose() {
    widget.step.removeListener(_onStepChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onStepChanged() {
    final followsEnd =
        !_scrollController.hasClients ||
        _scrollController.position.extentAfter <= _followThreshold;
    setState(() {});
    if (!followsEnd) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final mediaQuery = MediaQuery.of(context);
    final bottomInset = mediaQuery.padding.bottom;
    final maxHeight = mediaQuery.size.height * 0.72;
    final step = widget.step.value;
    final copyPayload = buildStepCopyPayload(step);

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 12, 12, bottomInset + 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          color: colors.raise,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(34),
            side: BorderSide(color: colors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DetailSheetHeader(
                  step: step,
                  onClose: () => Navigator.of(context).pop(),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    child: step.kind == ActivityStepKind.thought
                        ? _ThoughtDetailBody(step: step)
                        : _ToolDetailBody(step: step),
                  ),
                ),
                if (copyPayload.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _CopyChip(
                      copied: isCopied,
                      onPressed: () =>
                          unawaited(copyTextWithFeedback(copyPayload)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailSheetHeader extends StatelessWidget {
  const new({required this.step, required this.onClose});

  final ActivityStep step;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final title = formatCompletedStepTitle(step);
    final subtitle = formatStepDetailSubtitle(step);
    final iconColor = switch (resolveActivityStepStatus(step)) {
      ActivityStepStatus.failed => colors.alert,
      ActivityStepStatus.running => colors.accent,
      ActivityStepStatus.completed => colors.ink,
    };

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
          child: Icon(activityStepIconData(step), size: 20, color: iconColor),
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
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  style: ApolloTypography.mono(colors).copyWith(
                    fontSize: 12.5,
                    height: 17 / 12.5,
                    color: colors.ink3,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        ApolloRoundIconButton(
          tooltip: 'Close',
          onPressed: onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

class _ThoughtDetailBody extends StatelessWidget {
  const new({required this.step});

  final ActivityStep step;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final paragraphs = splitThoughtParagraphs(step.text);
    final textStyle = ApolloTypography.body(colors)
        .copyWith(fontSize: 15.5, height: 23 / 15.5, color: colors.ink2);

    if (paragraphs.isEmpty) {
      return Text(
        'No thought details recorded.',
        style: textStyle.copyWith(color: colors.ink3),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < paragraphs.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          SelectableText(paragraphs[i], style: textStyle),
        ],
      ],
    );
  }
}

class _ToolDetailBody extends StatelessWidget {
  const new({required this.step});

  final ActivityStep step;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final inputSection = extractStepInputSection(step);
    final approvalReason = extractStepApprovalReason(step);
    final promptOutcome = extractStepPromptOutcomeSection(step);
    final error = extractStepError(step);
    final result = extractStepResult(step);
    final hasError = error != null;
    final structuredResults = promptOutcome == null
        ? extractStructuredResults(result)
        : null;

    final hasPrecedingSection = inputSection != null || approvalReason != null;
    if (!hasPrecedingSection &&
        promptOutcome == null &&
        !hasError &&
        result == null) {
      return Text(
        step.status == ActivityStepStatus.running
            ? 'Running…'
            : 'No tool details recorded.',
        style: ApolloTypography.rowValue(colors).copyWith(color: colors.ink3),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inputSection != null) ...[
          _SectionHeading(label: inputSection.label),
          const SizedBox(height: 7),
          _PopupCodeBox(text: inputSection.content),
        ],
        if (approvalReason != null) ...[
          if (inputSection != null) const SizedBox(height: 16),
          const _SectionHeading(label: 'Why it was flagged'),
          const SizedBox(height: 7),
          _PopupCodeBox(text: approvalReason),
        ],
        if (hasError) ...[
          if (hasPrecedingSection) const SizedBox(height: 16),
          _SectionHeading(label: 'Error', color: colors.alert),
          const SizedBox(height: 7),
          _PopupCodeBox(text: error, textColor: colors.alert),
        ],
        if (promptOutcome != null) ...[
          if (hasPrecedingSection || hasError) const SizedBox(height: 16),
          _SectionHeading(label: promptOutcome.label),
          const SizedBox(height: 7),
          _PopupCodeBox(text: promptOutcome.content),
        ] else if (result != null) ...[
          if (hasPrecedingSection || hasError) const SizedBox(height: 16),
          if (structuredResults != null) ...[
            _SectionHeading(
              label: 'Result · ${structuredResults.displayCount} found',
            ),
            const SizedBox(height: 7),
            _StructuredResultList(results: structuredResults),
          ] else ...[
            const _SectionHeading(label: 'Result'),
            const SizedBox(height: 7),
            _PopupCodeBox(text: formatPrettyJsonOrRaw(result)),
          ],
        ],
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const new({required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Text(
      label,
      style: ApolloTypography.sectionLabel(colors)
          .copyWith(color: color ?? colors.ink3),
    );
  }
}

class _PopupCodeBox extends StatelessWidget {
  const new({required this.text, this.textColor});

  final String text;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.popSunk,
        borderRadius: BorderRadius.circular(18),
      ),
      child: SelectableText(
        text,
        style: ApolloTypography.mono(colors).copyWith(
          fontSize: 13,
          height: 20 / 13,
          color: textColor ?? colors.ink,
        ),
      ),
    );
  }
}

class _StructuredResultList extends StatelessWidget {
  const new({required this.results});

  final ActivityStepStructuredResults results;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in results.items.indexed) ...[
          if (index > 0) Divider(color: colors.line),
          _ResultRow(item: item),
        ],
      ],
    );
  }
}

class _ResultRow extends StatelessWidget {
  const new({required this.item});

  final ActivityStepResultItem item;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final destination = item.destination;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              item.title,
              style: ApolloTypography.rowValue(colors).copyWith(
                fontSize: 15,
                height: 20 / 15,
                color: destination == null ? colors.ink : colors.accent,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (item.subtitle case final subtitle?) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                subtitle,
                style: ApolloTypography.mono(
                  colors,
                ).copyWith(fontSize: 12, height: 16 / 12, color: colors.ink3),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
    if (destination == null) return row;
    return Semantics(
      link: true,
      child: ApolloInkWell(
        onTap: () => unawaited(ExternalLinks.open(context, destination)),
        child: row,
      ),
    );
  }
}

class _CopyChip extends StatelessWidget {
  const new({required this.copied, required this.onPressed});

  final bool copied;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final foreground = copied ? colors.accent : colors.ink;
    final icon = copied ? Icons.check_rounded : Icons.copy_rounded;
    final label = copied ? 'Copied' : 'Copy';
    return Material(
      color: copied ? colors.wash : colors.popSunk,
      borderRadius: BorderRadius.circular(20),
      child: ApolloInkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onPressed,
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 8),
                Text(label, style: ApolloTypography.segmentLabel(foreground)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
