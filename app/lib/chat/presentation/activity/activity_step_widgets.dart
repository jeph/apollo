import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/attachments/attachment_card.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

const ValueListenable<List<ActivityStep>> noLiveActivitySteps =
    AlwaysStoppedAnimation([]);

typedef _LiveHeadline = ({Key key, IconData icon, String label, bool failed});

class LiveActivityLine extends StatelessWidget {
  const new({required this.steps, this.activePrompt, super.key});

  final ValueListenable<List<ActivityStep>> steps;
  final ChatActivePrompt? activePrompt;

  _LiveHeadline _headline() {
    if (activePrompt case final prompt?) {
      return (
        key: ValueKey<String>(
          'live-prompt:${prompt.promptId}:${prompt.kind.name}',
        ),
        icon: activityStepIconDataForKind(resolveActivePromptIconKind(prompt)),
        label: formatActivePromptLiveLabel(prompt),
        failed: false,
      );
    }
    final step = resolveCurrentLiveActivityStep(steps.value);
    if (step == null) {
      return (
        key: const ValueKey<String>('live-thinking'),
        icon: defaultActivityStepIcon,
        label: defaultLiveActivityLabel,
        failed: false,
      );
    }
    final label = formatLiveActivityLabel(step);
    return (
      key: ValueKey<String>('${step.stepId}:${step.status.name}:$label'),
      icon: activityStepIconData(step),
      label: label,
      failed: resolveActivityStepStatus(step) == ActivityStepStatus.failed,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ExpandableActivitySection(
      key: const ValueKey<String>('live-activity-line'),
      steps: steps,
      expandHeader: true,
      header: VisibleChatBuilder(
        listenable: steps,
        select: _headline,
        builder: (context) {
          final colors = context.apolloColors;
          final headline = _headline();
          return ViewportTickerMode(
            child: AmbientTickerMode(
              child: _LiveActivityLabel(
                switcherKey: headline.key,
                icon: headline.icon,
                iconColor: headline.failed ? colors.alert : colors.accent,
                label: headline.label,
                animate: activePrompt == null,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LiveActivityLabel extends StatefulWidget {
  const new({
    required this.switcherKey,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.animate,
  });

  final Key switcherKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final bool animate;

  @override
  State<_LiveActivityLabel> createState() => _LiveActivityLabelState();
}

class _LiveActivityLabelState extends State<_LiveActivityLabel>
    with SingleTickerProviderStateMixin {
  late final _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 1,
    end: 0.55,
  ).chain(CurveTween(curve: Curves.easeInOut)).animate(_breathe);

  void _syncAnimation() {
    if (!widget.animate || MediaQuery.disableAnimationsOf(context)) {
      _breathe.reset();
    } else if (!_breathe.isAnimating) {
      _breathe.repeat(reverse: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _LiveActivityLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation();
    }
  }

  @override
  void dispose() {
    _breathe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.centerLeft,
          children: [...previousChildren, ?currentChild],
        );
      },
      transitionBuilder: (child, animation) {
        final offset = Tween<Offset>(
          begin: const Offset(0, 0.2),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      child: Row(
        key: widget.switcherKey,
        children: [
          Icon(widget.icon, size: 16, color: widget.iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: FadeTransition(
              opacity: _opacity,
              child: Text(
                widget.label,
                style: ApolloTypography.rowValue(colors)
                    .copyWith(fontSize: 15, height: 20 / 15, color: colors.ink),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CompletedActivityFold extends StatelessWidget {
  const new({required this.steps, super.key});

  final List<ActivityStep> steps;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final summary = formatCompletedActivitySummary(steps);

    return _ExpandableActivitySection(
      key: const ValueKey<String>('completed-activity-fold'),
      steps: AlwaysStoppedAnimation(steps),
      expandHeader: false,
      header: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: 16,
            color: colors.ink2,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              summary,
              style: ApolloTypography.rowValue(colors)
                  .copyWith(fontSize: 15, height: 20 / 15, color: colors.ink2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

final class ActivityResizeNotification extends Notification {
  const new(this.heightChange);

  final double heightChange;
}

class _ExpandableActivitySection extends StatefulWidget {
  const new({
    required this.steps,
    required this.header,
    required this.expandHeader,
    super.key,
  });

  final ValueListenable<List<ActivityStep>> steps;
  final Widget header;
  final bool expandHeader;

  @override
  State<_ExpandableActivitySection> createState() =>
      _ExpandableActivitySectionState();
}

class _ExpandableActivitySectionState
    extends State<_ExpandableActivitySection> {
  late String? _expandedStepId =
      PageStorage.maybeOf(context)?.readState(context) as String?;
  ValueNotifier<ActivityStep>? _selectedStep;

  @override
  void initState() {
    super.initState();
    widget.steps.addListener(_updateSelectedStep);
  }

  @override
  void didUpdateWidget(covariant _ExpandableActivitySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.steps == widget.steps) return;
    oldWidget.steps.removeListener(_updateSelectedStep);
    widget.steps.addListener(_updateSelectedStep);
    if (_selectedStep == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateSelectedStep();
    });
  }

  @override
  void dispose() {
    widget.steps.removeListener(_updateSelectedStep);
    super.dispose();
  }

  void _updateSelectedStep() {
    final selected = _selectedStep;
    if (selected == null) return;
    final stepId = selected.value.stepId;
    final step = widget.steps.value
        .where((candidate) => candidate.stepId == stepId)
        .firstOrNull;
    if (step != null) selected.value = step;
  }

  String? get _firstStepId => widget.steps.value.firstOrNull?.stepId;

  bool get _expanded => _firstStepId != null && _firstStepId == _expandedStepId;

  void _toggleExpanded() {
    final firstStepId = _firstStepId;
    if (firstStepId == null) {
      return;
    }
    setState(() => _expandedStepId = _expanded ? null : firstStepId);
    PageStorage.maybeOf(context)?.writeState(context, _expandedStepId);
    final height = _ActivityStepRow.height * widget.steps.value.length;
    ActivityResizeNotification(_expanded ? height : -height).dispatch(context);
  }

  void _openStep(ActivityStep step) {
    final picture = resolveScreenLook(step)?.picture;
    unawaited(
      picture == null
          ? _openStepDetail(step)
          : AttachmentCard.remote(picture).open(context),
    );
  }

  Future<void> _openStepDetail(ActivityStep step) async {
    final selected = ValueNotifier(step);
    setState(() => _selectedStep = selected);
    try {
      await showActivityStepDetailSheet(context, step: selected);
    } finally {
      selected.dispose();
      if (mounted) {
        setState(() => _selectedStep = null);
      } else {
        _selectedStep = null;
      }
    }
  }

  Widget _buildHeader(ApolloColors colors) => _ActivityRow(
    height: 32,
    onTap: _firstStepId != null ? _toggleExpanded : null,
    child: Row(
      children: [
        if (widget.expandHeader)
          Expanded(child: widget.header)
        else
          Flexible(child: widget.header),
        if (_firstStepId != null) ...[
          const SizedBox(width: 8),
          Icon(
            _expanded
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: colors.ink3,
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return VisibleChatBuilder(
      listenable: widget.steps,
      select: () => _firstStepId,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context.apolloColors),
          if (_expanded)
            VisibleChatBuilder(
              listenable: widget.steps,
              builder: (context) => ActivityStepList(
                steps: widget.steps.value,
                selectedStepId: _selectedStep?.value.stepId,
                onSelectStep: _openStep,
              ),
            ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const new({
    required this.height,
    required this.onTap,
    required this.child,
    this.selected = false,
  });

  final double height;
  final VoidCallback? onTap;
  final Widget child;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    const inset = 10.0;
    const radius = BorderRadius.all(Radius.circular(14));
    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            left: -inset,
            right: -inset,
            child: Material(
              color: selected ? context.apolloColors.sunk : Colors.transparent,
              borderRadius: radius,
              child: ApolloInkWell(
                onTap: onTap,
                borderRadius: radius,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: inset),
                  child: child,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ActivityStepList extends StatefulWidget {
  const new({
    required this.steps,
    required this.onSelectStep,
    this.selectedStepId,
    super.key,
  });

  final List<ActivityStep> steps;
  final String? selectedStepId;
  final ValueChanged<ActivityStep> onSelectStep;

  @override
  State<ActivityStepList> createState() => _ActivityStepListState();
}

class _ActivityStepListState extends State<ActivityStepList> {
  final _rows = <String, _ActivityStepRow>{};

  /// Reuses the widget of an unchanged step, so that its row doesn't rebuild
  /// while another step streams.
  _ActivityStepRow _row(ActivityStep step) {
    final selected = widget.selectedStepId == step.stepId;
    final shown = _rows[step.stepId];
    if (shown != null && shown.step == step && shown.selected == selected) {
      return shown;
    }
    return _rows[step.stepId] = _ActivityStepRow(
      key: ValueKey<String>('activity-step-row-${step.stepId}'),
      step: step,
      selected: selected,
      onTap: () => widget.onSelectStep(step),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 7.5,
          top: -4,
          bottom: 20,
          width: 1,
          child: ColoredBox(color: colors.line2),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final step in widget.steps) _row(step)],
        ),
      ],
    );
  }
}

class _ActivityStepRow extends StatelessWidget {
  const new({
    required this.step,
    required this.selected,
    required this.onTap,
    super.key,
  });

  static const height = 38.0;

  final ActivityStep step;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final title = formatCompletedStepTitle(step);
    final detail = extractStepSummaryDetail(step);
    final duration = formatStepDuration(step.durationMs);
    final opensPicture = resolveScreenLook(step)?.picture != null;
    final status = resolveActivityStepStatus(step);
    final iconColor = switch (status) {
      ActivityStepStatus.running => colors.accent,
      ActivityStepStatus.failed => colors.alert,
      ActivityStepStatus.completed => colors.ink2,
    };
    final rowBackground = selected ? colors.sunk : colors.bg;
    final titleText = Text(
      title,
      style: ApolloTypography.rowValue(colors).copyWith(
        fontSize: 15,
        height: 20 / 15,
        fontWeight: FontWeight.w500,
        color: status == ActivityStepStatus.failed ? colors.alert : colors.ink,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return _ActivityRow(
      height: height,
      onTap: onTap,
      selected: selected,
      child: Row(
        children: [
          Ink(
            color: rowBackground,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Icon(
                activityStepIconData(step),
                size: 16,
                color: iconColor,
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (opensPicture)
            Expanded(
              child: Row(
                children: [
                  Flexible(child: titleText),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: colors.ink3,
                  ),
                ],
              ),
            )
          else if (detail == null)
            Expanded(child: titleText)
          else ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: titleText,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                detail,
                style: ApolloTypography.rowValue(
                  colors,
                ).copyWith(fontSize: 15, height: 20 / 15, color: colors.ink2),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          if (duration != null) ...[
            const SizedBox(width: 10),
            Text(
              duration,
              style: ApolloTypography.mono(colors)
                  .copyWith(fontSize: 12, height: 16 / 12, color: colors.ink3),
            ),
          ],
        ],
      ),
    );
  }
}
