import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/assistant/presentation/assistant_call_button.dart';
import 'package:apollo/assistant/presentation/beside_layout.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/desktop/presentation/keyless_window.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

const _folding = Duration(milliseconds: 160);
const _foldedScale = 0.3;
const _gap = 12.0;

/// What the window beside Pip shows during a Live call.
class const BesidePip({
  required final ValueListenable<BubbleSide?> side,
  required final AppearanceController appearance,
  required final ValueChanged<BubbleGesture> onChosen,

  /// Where the window takes clicks. Everywhere else they reach what is behind.
  required final ValueChanged<ClickableBox> onMoved,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => KeylessWindow(
    appearance: appearance,
    child: ValueListenableBuilder(
      valueListenable: side,
      builder: (_, side, _) => side == null
          ? const SizedBox.shrink()
          : _Side(side: side, onChosen: onChosen, onMoved: onMoved),
    ),
  );
}

class const _Side({
  required final BubbleSide side,
  required final ValueChanged<BubbleGesture> onChosen,
  required final ValueChanged<ClickableBox> onMoved,
}) extends StatefulWidget {
  @override
  State<_Side> createState() => _SideState();
}

class _SideState() extends State<_Side> {
  /// Stay until they have folded in.
  List<CallButton>? _buttons;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(_Side oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    switch (widget.side.content) {
      case ButtonsBesideBubble(:final buttons):
        _buttons = buttons;
      case null:
    }
  }

  void _place(Rect area, double cornerRadius) {
    if (!mounted) return;
    widget.onMoved(
      ClickableBox(
        left: area.left,
        top: area.top,
        width: area.width,
        height: area.height,
        cornerRadius: cornerRadius,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.side;
    final buttons = _buttons;
    if (buttons == null) return const SizedBox.shrink();
    return _buildButtons(buttons, isOpen: side.content != null);
  }

  Widget _buildButtons(List<CallButton> buttons, {required bool isOpen}) {
    final side = widget.side;
    final isOnRight = side.isBubbleOnRight;
    return CustomSingleChildLayout(
      delegate: BesideLayout(
        isOnRight: isOnRight,
        middle: side.bubble,
        onMoved: (area) => _place(area, AssistantCallButton.size / 2),
      ),
      child: IgnorePointer(
        ignoring: !isOpen,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: isOpen ? 1 : 0),
          duration: _folding,
          curve: Curves.easeInOut,
          builder: (context, open, child) => Opacity(
            opacity: open,
            child: Transform.scale(
              scale: _foldedScale + (1 - _foldedScale) * open,
              alignment: isOnRight
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: child,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: _gap,
            textDirection: isOnRight ? TextDirection.rtl : TextDirection.ltr,
            children: [for (final button in buttons) _buildButton(button)],
          ),
        ),
      ),
    );
  }

  Widget _buildButton(CallButton button) => AssistantCallButton(
    key: ValueKey(button.gesture),
    button: button,
    onTap: () => widget.onChosen(button.gesture),
  );
}
