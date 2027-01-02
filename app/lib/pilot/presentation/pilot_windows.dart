import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/desktop/presentation/keyless_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/pilot/data/desktop_pilot_screen.dart';
import 'package:apollo/pilot/data/pilot_controls_rules.dart';
import 'package:apollo/pilot/presentation/pilot_banner.dart';
import 'package:apollo/pilot/presentation/pilot_question_card.dart';
import 'package:flutter/widgets.dart';

/// What the window of Pilot's banner shows.
class const PilotBannerWindow({
  required final DesktopPilotScreen screen,
  required final AppearanceController appearance,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => KeylessWindow(
    appearance: appearance,
    child: PilotBanner(
      text: pilotWording.isOn,
      stopLabel: pilotWording.stop,
      onStop: screen.stop,
      onHeld: screen.holdBanner,
      onDragged: (way) => screen.dragBanner(way.dx, way.dy),
      onMeasured: (size) => screen.bannerMeasured(size.width, size.height),
    ),
  );
}

/// What the window of Skydive's questions shows.
class const PilotQuestionWindow({
  required final DesktopPilotScreen screen,
  required final AppearanceController appearance,
  required final Duration pause,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => KeylessWindow(
    appearance: appearance,
    child: ValueListenableBuilder(
      valueListenable: screen.question,
      builder: (_, question, _) => question == null
          ? const SizedBox.shrink()
          : _CoverWatch(
              key: ValueKey(question.number),
              onChanged: (isUncovered) =>
                  screen.cardUncovered(isUncovered: isUncovered),
              child: PilotQuestionCard(
                title: question.title,
                consequence: question.consequence,
                isAtTop: question.isAtTop,
                isShown: question.isShown,
                pause: pause,
                decline: pilotWording.decline,
                agree: pilotWording.agree,
                onAnswered: (mayGoOn) => screen.answer(mayGoOn: mayGoOn),
                onPlaced: _place,
              ),
            ),
    ),
  );

  void _place(Rect area, {required bool isWhole}) => screen.cardPlaced(
    ClickableBox(
      left: area.left,
      top: area.top,
      width: area.width,
      height: area.height,
      cornerRadius: PilotQuestionCard.cornerRadius,
    ),
    isWhole: isWhole,
  );
}

/// Tells whether the window of [child] is open and not completely covered.
class const _CoverWatch({
  required final ValueChanged<bool> onChanged,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<_CoverWatch> createState() => _CoverWatchState();
}

class _CoverWatchState()
    extends State<_CoverWatch>
    with WidgetsBindingObserver, WindowStateObserver {
  @override
  void initState() {
    super.initState();
    if (windowState case final state?) didChangeWindowState(state);
  }

  @override
  void didChangeWindowState(AppLifecycleState state) => widget.onChanged(
    state == AppLifecycleState.resumed || state == AppLifecycleState.inactive,
  );

  @override
  Widget build(BuildContext context) => widget.child;
}
