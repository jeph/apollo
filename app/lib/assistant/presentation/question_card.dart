import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/presentation/beside_layout.dart';
import 'package:apollo/chat/domain/approval_rules.dart';
import 'package:apollo/chat/domain/approval_wording.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/prompts/approval_actions.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:material_ui/material_ui.dart';

const _restingOpacity = 0.45;
const _waking = Duration(milliseconds: 150);

/// Of a command that doesn't fit.
const _startLines = 3;

/// A command that Hermes wants to run. It can only be approved here when all of
/// it can be read, which needs a new key to be checked again.
class const QuestionCard({
  required final LiveApproval approval,

  /// How far down Pip's middle is.
  required final double middle,

  /// Someone may have been about to click what was there before.
  required final Duration pause,
  required final ValueChanged<String> onAnswered,
  required final VoidCallback onOpenChat,
  required final ValueChanged<Rect> onMoved,
  super.key,
}) extends StatefulWidget {
  static const cornerRadius = 24.0;

  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState() extends State<QuestionCard> {
  bool _fits = true;
  late Timer _pause;
  bool _isResting = true;

  @override
  void initState() {
    super.initState();
    _startPause();
  }

  @override
  void didUpdateWidget(QuestionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Its buttons can have moved to where others were.
    if (widget.approval != oldWidget.approval) _rest();
  }

  @override
  void dispose() {
    _pause.cancel();
    super.dispose();
  }

  void _startPause() =>
      _pause = Timer(widget.pause, () => setState(() => _isResting = false));

  void _rest() {
    _pause.cancel();
    _isResting = true;
    _startPause();
  }

  /// Also one that misses the buttons by a little.
  void _press(PointerDownEvent _) {
    if (_isResting) _rest();
  }

  void _shorten() {
    if (!mounted || !_fits) return;
    setState(() {
      _fits = false;
      _rest();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return CustomSingleChildLayout(
      delegate: BesideLayout(
        isOnRight: true,
        isAsWideAsWindow: true,
        middle: widget.middle,
        onMoved: widget.onMoved,
        onTooHigh: _fits ? _shorten : null,
      ),
      child: Listener(
        onPointerDown: _press,
        behavior: HitTestBehavior.opaque,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bg,
            border: Border.all(color: colors.ink2),
            borderRadius: BorderRadius.circular(QuestionCard.cornerRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [..._buildTexts(colors), _buildChoices()],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTexts(ApolloColors colors) {
    final (:prompt, :error, promptId: _, isSubmitting: _) = widget.approval;
    final style = ApolloTypography.rowValue(colors)
        .copyWith(fontSize: 13, height: 18 / 13, color: colors.ink2);
    final details = _fits ? approvalReason(prompt) : approvalTooLong;
    final deadline = approvalDeadline(prompt);
    return [
      Semantics(
        header: true,
        child: Text(
          approvalQuestion,
          style: ApolloTypography.buttonLabel(colors.ink)
              .copyWith(fontSize: 16),
        ),
      ),
      DecoratedBox(
        decoration: BoxDecoration(
          color: colors.sunk,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Text(
            visibleCommand(prompt.command),
            textDirection: TextDirection.ltr,
            maxLines: _fits ? null : _startLines,
            overflow: _fits ? null : TextOverflow.ellipsis,
            style: ApolloTypography.mono(colors)
                .copyWith(fontSize: 13, height: 20 / 13, color: colors.ink),
          ),
        ),
      ),
      if (details != null) Text(details, style: style),
      if (deadline != null) Text(deadline, style: style),
      if (error != null)
        Text(error, style: style.copyWith(color: colors.alert)),
    ];
  }

  Widget _buildChoices() {
    final (:prompt, :isSubmitting, promptId: _, error: _) = widget.approval;
    return IgnorePointer(
      ignoring: _isResting,
      child: AnimatedOpacity(
        opacity: _isResting ? _restingOpacity : 1,
        duration: _isResting ? Duration.zero : _waking,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            if (!_fits)
              PromptActionButton(
                label: approvalOpenChat,
                style: ChatPromptActionStyle.primary,
                onPressed: widget.onOpenChat,
              ),
            ApprovalActions(
              actions: [
                for (final action in prompt.actions)
                  if (_fits || !needsWholeCommand(action)) action,
              ],
              onChosen: isSubmitting
                  ? null
                  : (action) => widget.onAnswered(action.choice),
            ),
          ],
        ),
      ),
    );
  }
}
