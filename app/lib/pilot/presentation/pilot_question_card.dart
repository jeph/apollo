import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/presentation/beside_layout.dart';
import 'package:material_ui/material_ui.dart';

/// Of a title that doesn't fit.
const _startLines = 3;

/// Asks before Skydive does something that can't be undone. Without an answer
/// it goes on, which only a question that can be read to its end allows.
class const PilotQuestionCard({
  required final String title,
  required final String consequence,
  required final bool isAtTop,

  /// The window is there, so the [pause] begins.
  required final bool isShown,

  /// Someone may have been about to click what was there before.
  required final Duration pause,
  required final String decline,
  required final String agree,
  required final ValueChanged<bool> onAnswered,
  required final void Function(Rect area, {required bool isWhole}) onPlaced,
  super.key,
}) extends StatefulWidget {
  static const cornerRadius = 24.0;

  @override
  State<PilotQuestionCard> createState() => _PilotQuestionCardState();
}

class _PilotQuestionCardState() extends State<PilotQuestionCard> {
  bool _fits = true;
  bool _isResting = true;
  Timer? _pause;

  @override
  void initState() {
    super.initState();
    if (widget.isShown) _rest();
  }

  @override
  void didUpdateWidget(PilotQuestionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isShown && !oldWidget.isShown) _rest();
  }

  @override
  void dispose() {
    _pause?.cancel();
    super.dispose();
  }

  void _rest() {
    _pause?.cancel();
    _pause = Timer(widget.pause, () => setState(() => _isResting = false));
  }

  /// Also one that misses the buttons by a little.
  void _press(PointerDownEvent _) {
    if (_isResting && widget.isShown) _rest();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return CustomSingleChildLayout(
      delegate: BesideLayout(
        isOnRight: true,
        isAsWideAsWindow: true,
        middle: widget.isAtTop ? 0 : double.infinity,
        onMoved: (area) => widget.onPlaced(area, isWhole: _fits),
        onTooHigh: _fits ? () => setState(() => _fits = false) : null,
      ),
      child: Listener(
        onPointerDown: _press,
        behavior: HitTestBehavior.opaque,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.raise,
            border: Border.all(color: colors.line),
            borderRadius: BorderRadius.circular(PilotQuestionCard.cornerRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    widget.title,
                    maxLines: _fits ? null : _startLines,
                    overflow: _fits ? null : TextOverflow.ellipsis,
                    style: ApolloTypography.buttonLabel(colors.ink)
                        .copyWith(fontSize: 17),
                  ),
                ),
                Text(
                  widget.consequence,
                  style: ApolloTypography.rowValue(colors)
                      .copyWith(color: colors.ink2),
                ),
                _buildButtons(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A mistaken no does no harm, so only the yes has to wait.
  Widget _buildButtons() => Row(
    spacing: 8,
    children: [
      Expanded(
        child: ApolloButton(
          label: widget.decline,
          variant: .quiet,
          onPressed: () => widget.onAnswered(false),
        ),
      ),
      if (_fits)
        Expanded(
          child: ApolloButton(
            label: widget.agree,
            onPressed: _isResting ? null : () => widget.onAnswered(true),
          ),
        ),
    ],
  );
}
