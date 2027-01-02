import 'dart:async';

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/activity/status_chips.dart';
import 'package:apollo/chat/presentation/attachments/attachment_card.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

const ValueListenable<List<ActivityStep>> noLiveActivitySteps =
    AlwaysStoppedAnimation([]);

/// The live steps that were on screen last. The finished message shows them
/// until its own have loaded.
final class LatestLiveActivity() {
  List<ActivityStep> _steps = const [];

  List<ActivityStep>? _stepsOf(ChatMessage message) =>
      _steps.isNotEmpty && _steps.first.stepId == message.firstStepId
      ? _steps
      : null;
}

class const ActivityHandoverScope({
  required final LatestLiveActivity latest,
  required super.child,
  super.key,
}) extends InheritedWidget {
  static LatestLiveActivity? _maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ActivityHandoverScope>()?.latest;

  @override
  bool updateShouldNotify(ActivityHandoverScope oldWidget) =>
      latest != oldWidget.latest;
}

typedef _LiveHeadline = ({Key key, IconData icon, String label, bool failed});

class const LiveActivityLine({
  required final String? conversationId,
  required final ValueListenable<List<ActivityStep>> steps,
  final ChatActivePrompt? activePrompt,
  super.key,
}) extends StatelessWidget {
  _LiveHeadline _headline() {
    if (activePrompt case final prompt?) {
      return (
        key: ValueKey<String>(
          'live-prompt:${prompt.promptId}:${prompt.kind.name}',
        ),
        icon: activePromptIcon(prompt.kind),
        label: prompt.kind.waitingLabel,
        failed: false,
      );
    }
    final step = resolveCurrentLiveActivityStep(steps.value);
    if (step == null) {
      return (
        key: const ValueKey<String>('live-thinking'),
        icon: thinkingIcon,
        label: defaultLiveActivityLabel,
        failed: false,
      );
    }
    final label = formatLiveActivityLabel(step);
    return (
      key: ValueKey<String>('${step.stepId}:${step.status.name}:$label'),
      icon: activityStepIcon(step),
      label: label,
      failed: resolveActivityStepStatus(step) == ActivityStepStatus.failed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final activity = _buildActivity(context);
    return VisibleChatBuilder(
      listenable: steps,
      select: () => steps.value.statuses.length,
      builder: (_) {
        final statuses = steps.value.statuses;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [if (statuses.isNotEmpty) StatusChips(statuses), activity],
        );
      },
    );
  }

  Widget _buildActivity(BuildContext context) {
    return _ExpandableActivitySection(
      key: const ValueKey<String>('live-activity-line'),
      conversationId: conversationId,
      steps: steps,
      onShowSteps: (steps) =>
          ActivityHandoverScope._maybeOf(context)?._steps = steps,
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

class const _LiveActivityLabel({
  required final Key switcherKey,
  required final IconData icon,
  required final Color iconColor,
  required final String label,
  required final bool animate,
}) extends StatelessWidget {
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

class const CompletedActivityFold({
  required final ChatMessage message,
  final LoadActivitySteps? loadSteps,
  super.key,
}) extends StatefulWidget {
  @override
  State<CompletedActivityFold> createState() => _CompletedActivityFoldState();
}

class _CompletedActivityFoldState() extends State<CompletedActivityFold> {
  late List<ActivityStep>? _steps =
      widget.message.steps ??
      ActivityHandoverScope._maybeOf(context)?._stepsOf(widget.message);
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
      conversationId: widget.message.conversationId,
      steps: AlwaysStoppedAnimation(_steps ?? const []),
      stepCount: stepCount,
      firstStepId: widget.message.firstStepId,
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

final class const ActivityResizeNotification(final double heightChange)
    extends Notification;

typedef _ExpansionId = ({String? conversationId, String firstStepId});

class const _ExpandableActivitySection({
  required final String? conversationId,
  required final ValueListenable<List<ActivityStep>> steps,
  required final Widget header,
  required final bool expandHeader,

  /// The number of steps in storage, set for steps that load on demand.
  final int? stepCount,

  /// Set for steps that load on demand. Live and saved activity with the same
  /// first step stay expanded or folded together.
  final String? firstStepId,

  /// Called when a press on the header may expand the section, so the steps
  /// are there by the time it does.
  final VoidCallback? loadSteps,
  final ValueChanged<List<ActivityStep>>? onShowSteps,
  super.key,
}) extends StatefulWidget {
  @override
  State<_ExpandableActivitySection> createState() =>
      _ExpandableActivitySectionState();
}

class _ExpandableActivitySectionState()
    extends State<_ExpandableActivitySection> {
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

  int get _stepCount =>
      widget.stepCount ?? widget.steps.value.withoutStatuses.length;

  _ExpansionId? get _expansionId {
    if (_stepCount == 0) return null;
    final firstStepId =
        widget.firstStepId ?? widget.steps.value.firstOrNull?.stepId;
    if (firstStepId == null) return null;
    return (conversationId: widget.conversationId, firstStepId: firstStepId);
  }

  bool get _expanded {
    final id = _expansionId;
    return id != null &&
        PageStorage.of(context).readState(context, identifier: id) != null;
  }

  double get _stepsHeight => _ActivityStepRow.height * _stepCount;

  void _toggleExpanded() {
    final expanded = !_expanded;
    setState(
      () => PageStorage.of(
        context,
      ).writeState(context, expanded ? true : null, identifier: _expansionId),
    );
    if (expanded) widget.loadSteps?.call();
    final height = _stepsHeight;
    ActivityResizeNotification(expanded ? height : -height).dispatch(context);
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
      if (mounted) setState(() => _selectedStep = null);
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

  Widget _buildSteps(BuildContext context) {
    final steps = widget.steps.value;
    if (steps.isEmpty) return SizedBox(height: _stepsHeight);
    widget.onShowSteps?.call(steps);
    return ActivityStepList(
      steps: steps.withoutStatuses,
      selectedStepId: _selectedStep?.value.stepId,
      onSelectStep: _openStep,
    );
  }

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
            VisibleChatBuilder(listenable: widget.steps, builder: _buildSteps),
        ],
      ),
    );
  }
}

class const _ActivityRow({
  required final double height,
  required final VoidCallback? onTap,
  required final Widget child,
  final bool selected = false,
}) extends StatelessWidget {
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
                isButton: onTap != null,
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

class const ActivityStepList({
  required final List<ActivityStep> steps,
  required final ValueChanged<ActivityStep> onSelectStep,
  final String? selectedStepId,
  super.key,
}) extends StatefulWidget {
  @override
  State<ActivityStepList> createState() => _ActivityStepListState();
}

class _ActivityStepListState() extends State<ActivityStepList> {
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

class const _ActivityStepRow({
  required final ActivityStep step,
  required final bool selected,
  required final VoidCallback onTap,
  super.key,
}) extends StatelessWidget {
  static const height = 38.0;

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
              child: Icon(activityStepIcon(step), size: 16, color: iconColor),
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
