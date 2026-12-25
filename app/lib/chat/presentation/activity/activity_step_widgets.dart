import 'dart:async';

import 'package:apollo/appearance/presentation/ambient_animation.dart';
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
            child: _LiveActivityLabel(
              switcherKey: headline.key,
              icon: headline.icon,
              iconColor: headline.failed ? colors.alert : colors.accent,
              label: headline.label,
              animate: activePrompt == null,
            ),
          );
        },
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
    required this.animate,
  });

  static const _breath = Duration(milliseconds: 1800);
  static final _opacity = TweenSequence<double>([
    for (final (begin, end) in [(1.0, 0.55), (0.55, 1.0)])
      TweenSequenceItem(
        tween: Tween(
          begin: begin,
          end: end,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 1,
      ),
  ]);

  final Key switcherKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return AmbientAnimation(
      period: _breath,
      running: animate,
      builder: (phase) => AnimatedSwitcher(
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
                opacity: phase.drive(_opacity),
                child: Text(
                  label,
                  style: ApolloTypography.rowValue(
                    colors,
                  ).copyWith(fontSize: 15, height: 20 / 15, color: colors.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef LoadActivitySteps = Future<List<ActivityStep>> Function(ChatMessage);

class CompletedActivityFold extends StatefulWidget {
  const new({required this.message, this.loadSteps, super.key});

  final ChatMessage message;
  final LoadActivitySteps? loadSteps;

  @override
  State<CompletedActivityFold> createState() => _CompletedActivityFoldState();
}

class _CompletedActivityFoldState extends State<CompletedActivityFold> {
  late List<ActivityStep>? _steps = widget.message.steps;
  StoredActivity? _requested;

  @override
  void didUpdateWidget(covariant CompletedActivityFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    final message = widget.message;
    if (message.steps case final steps?) {
      _steps = steps;
      _requested = null;
    } else if (_steps != null || _requested != null) {
      unawaited(_loadSteps());
    }
  }

  Future<void> _loadSteps() async {
    final activity = widget.message.storedActivity;
    if (activity == null || activity == _requested) return;
    _requested = activity;
    try {
      final steps = await widget.loadSteps?.call(widget.message);
      if (mounted && _requested == activity) setState(() => _steps = steps);
    } on Exception {
      if (_requested == activity) _requested = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final stepCount = widget.message.stepCount;
    final summary = formatCompletedActivitySummary(stepCount);

    return _ExpandableActivitySection(
      key: const ValueKey<String>('completed-activity-fold'),
      steps: AlwaysStoppedAnimation(_steps ?? const []),
      stepCount: stepCount,
      expansionId: widget.message.identity,
      loadSteps: _loadSteps,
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
    this.stepCount,
    this.expansionId,
    this.loadSteps,
    super.key,
  });

  final ValueListenable<List<ActivityStep>> steps;

  /// The number of steps in storage, set for steps that load on demand.
  final int? stepCount;

  /// The section folds again when this changes. Defaults to the first step's
  /// ID.
  final String? expansionId;
  final Widget header;
  final bool expandHeader;

  /// Called when a press on the header may expand the section, so the steps
  /// are there by the time it does.
  final VoidCallback? loadSteps;

  @override
  State<_ExpandableActivitySection> createState() =>
      _ExpandableActivitySectionState();
}

class _ExpandableActivitySectionState
    extends State<_ExpandableActivitySection> {
  late String? _expandedId =
      PageStorage.maybeOf(context)?.readState(context) as String?;
  ValueNotifier<ActivityStep>? _selectedStep;

  @override
  void initState() {
    super.initState();
    widget.steps.addListener(_updateSelectedStep);
    if (_expanded) widget.loadSteps?.call();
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

  String? get _expansionId =>
      widget.expansionId ?? widget.steps.value.firstOrNull?.stepId;

  bool get _expanded => _expansionId != null && _expansionId == _expandedId;

  double get _stepsHeight =>
      _ActivityStepRow.height * (widget.stepCount ?? widget.steps.value.length);

  void _toggleExpanded() {
    final expansionId = _expansionId;
    if (expansionId == null) {
      return;
    }
    setState(() => _expandedId = _expanded ? null : expansionId);
    if (_expanded) widget.loadSteps?.call();
    PageStorage.maybeOf(context)?.writeState(context, _expandedId);
    final height = _stepsHeight;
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
    onTap: _expansionId != null ? _toggleExpanded : null,
    child: Row(
      children: [
        if (widget.expandHeader)
          Expanded(child: widget.header)
        else
          Flexible(child: widget.header),
        if (_expansionId != null) ...[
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
      select: () => _expansionId,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Listener(
            onPointerDown: (_) => widget.loadSteps?.call(),
            child: _buildHeader(context.apolloColors),
          ),
          if (_expanded)
            VisibleChatBuilder(
              listenable: widget.steps,
              builder: (context) => widget.steps.value.isEmpty
                  ? SizedBox(height: _stepsHeight)
                  : ActivityStepList(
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
