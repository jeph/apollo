import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:material_ui/material_ui.dart';

class LiveActivityLine extends StatefulWidget {
  const new({required this.steps, this.activePrompt, super.key});

  final List<ActivityStep> steps;
  final ChatActivePrompt? activePrompt;

  @override
  State<LiveActivityLine> createState() => _LiveActivityLineState();
}

class _LiveActivityLineState extends State<LiveActivityLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breatheController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final Animation<double> _breatheOpacity = TweenSequence<double>([
    TweenSequenceItem<double>(
      tween: Tween<double>(
        begin: 1,
        end: 0.55,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 50,
    ),
    TweenSequenceItem<double>(
      tween: Tween<double>(
        begin: 0.55,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 50,
    ),
  ]).animate(_breatheController);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBreatheAnimation();
  }

  @override
  void dispose() {
    _breatheController.dispose();
    super.dispose();
  }

  void _syncBreatheAnimation() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _breatheController
        ..stop()
        ..value = 0;
      return;
    }
    if (!_breatheController.isAnimating) {
      _breatheController.repeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final activePrompt = widget.activePrompt;
    final currentStep = resolveCurrentLiveActivityStep(widget.steps);
    final IconData icon;
    final Color iconColor;
    final String label;
    final Key switcherKey;

    if (activePrompt != null) {
      icon = activityStepIconDataForKind(
        resolveActivePromptIconKind(activePrompt),
      );
      iconColor = colors.accent;
      label = formatActivePromptLiveLabel(activePrompt);
      switcherKey = ValueKey<String>(
        'live-prompt:${activePrompt.promptId}:${activePrompt.kind.name}',
      );
    } else {
      icon = activityStepIconDataFor(currentStep);
      iconColor = currentStep?.status == ActivityStepStatus.failed
          ? colors.alert
          : colors.accent;
      label = currentStep == null
          ? defaultLiveActivityLabel
          : formatLiveActivityLabel(currentStep);
      switcherKey = ValueKey<String>(
        currentStep == null
            ? 'live-thinking'
            : '${currentStep.stepId}:${currentStep.status.name}:$label',
      );
    }

    return _ExpandableActivitySection(
      key: const ValueKey<String>('live-activity-line'),
      steps: widget.steps,
      expandHeader: true,
      header: _LiveActivityLabel(
        switcherKey: switcherKey,
        icon: icon,
        iconColor: iconColor,
        label: label,
        breatheOpacity: _breatheOpacity,
      ),
    );
  }
}

class _LiveActivityLabel extends StatelessWidget {
  const new({
    required this.switcherKey,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.breatheOpacity,
  });

  final Key switcherKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final Animation<double> breatheOpacity;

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
        key: switcherKey,
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: FadeTransition(
              opacity: breatheOpacity,
              child: Text(
                label,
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
    final hasFailure = steps.any(
      (step) => step.status == ActivityStepStatus.failed,
    );
    final summary = formatCompletedActivitySummary(steps);

    return _ExpandableActivitySection(
      key: const ValueKey<String>('completed-activity-fold'),
      steps: steps,
      expandHeader: false,
      header: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            hasFailure
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 16,
            color: hasFailure ? colors.alert : colors.ink2,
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

class _ExpandableActivitySection extends StatefulWidget {
  const new({
    required this.steps,
    required this.header,
    required this.expandHeader,
    super.key,
  });

  final List<ActivityStep> steps;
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
  String? _selectedStepId;

  bool get _expanded =>
      widget.steps.isNotEmpty && widget.steps.first.stepId == _expandedStepId;

  void _toggleExpanded() {
    if (widget.steps.isEmpty) {
      return;
    }
    setState(
      () => _expandedStepId = _expanded ? null : widget.steps.first.stepId,
    );
    PageStorage.maybeOf(context)?.writeState(context, _expandedStepId);
  }

  Future<void> _openStepDetail(ActivityStep step) async {
    setState(() => _selectedStepId = step.stepId);
    try {
      await showActivityStepDetailSheet(context, step: step);
    } finally {
      if (mounted) {
        setState(() => _selectedStepId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final canExpand = widget.steps.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ActivityRow(
          height: 32,
          onTap: canExpand ? _toggleExpanded : null,
          child: Row(
            children: [
              if (widget.expandHeader)
                Expanded(child: widget.header)
              else
                Flexible(child: widget.header),
              if (canExpand) ...[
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
        ),
        if (_expanded)
          ActivityStepList(
            steps: widget.steps,
            selectedStepId: _selectedStepId,
            onSelectStep: (step) => unawaited(_openStepDetail(step)),
          ),
      ],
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

class ActivityStepList extends StatelessWidget {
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
          children: [
            for (final step in steps)
              _ActivityStepRow(
                key: ValueKey<String>('activity-step-row-${step.stepId}'),
                step: step,
                selected: selectedStepId == step.stepId,
                onTap: () => onSelectStep(step),
              ),
          ],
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

  final ActivityStep step;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final title = formatCompletedStepTitle(step);
    final detail = extractStepSummaryDetail(step);
    final duration = formatStepDuration(step.durationMs);
    final iconColor = switch (step.status) {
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
        color: step.status == ActivityStepStatus.failed
            ? colors.alert
            : colors.ink,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return _ActivityRow(
      height: 38,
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
          if (detail == null)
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
