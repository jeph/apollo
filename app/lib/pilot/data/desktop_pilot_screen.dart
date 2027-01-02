import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/pilot/data/pilot_controls_rules.dart';
import 'package:apollo/pilot/domain/pilot_screen.dart';
import 'package:flutter/foundation.dart';

const _widest = 384.0;

/// Enough for the banner with the largest text.
const _bannerHeight = 120.0;

/// A card that nobody can see by then doesn't count as shown.
const _longestOpening = Duration(seconds: 2);

/// A question of Skydive on the screen. Two can have the same title, but never
/// the same [number].
final class ShownQuestion({
  required final int number,
  required final String title,
  required final bool isAtTop,
  final String consequence = '',
  final bool isShown = false,
}) {
  ShownQuestion _with({String? consequence, bool? isShown}) => ShownQuestion(
    number: number,
    title: title,
    isAtTop: isAtTop,
    consequence: consequence ?? this.consequence,
    isShown: isShown ?? this.isShown,
  );
}

/// The banner and the questions of Pilot on a computer, in a window each.
final class DesktopPilotScreen({
  required final FloatingWindows _windows,
  required final Displays _displays,
  required final ComputerStateSource _computer,
  required final void Function() _castMagic,
}) implements PilotScreen {
  void Function()? _onStop;
  Display? _display;
  FloatingWindow? _banner;
  StreamSubscription<DisplayLayout>? _changes;
  StreamSubscription<ComputerState>? _computerChanges;

  BarSpot _spot = topMiddle;
  ({double width, double height}) _bar = (width: 0, height: 0);
  DisplayArea? _grip;

  int _questions = 0;
  final _question = ValueNotifier<ShownQuestion?>(null);
  FloatingWindow? _card;
  Completer<QuestionView>? _view;

  /// Null until the card has its place in its window.
  bool? _isWhole;
  bool _isUncovered = false;
  bool _isScreenSeen = false;
  Completer<bool>? _answer;
  Future<void> _cardWork = Future.value();

  ValueListenable<ShownQuestion?> get question => _question;

  @override
  Future<bool> showBanner(
    String display, {
    required void Function() onStop,
  }) async {
    _onStop = onStop;
    _spot = topMiddle;
    try {
      _display = (await _displays.layout()).find(display);
      if (_onStop != onStop) return false;
      final window = await _windows.open((
        window: AppWindow.pilotBanner,
        width: _widest,
        height: _bannerHeight,
        center: _bannerCenter,
        clickable: [_barInWindow],
        mayTakeFocus: false,
        hiddenFromPictures: false,
        reportsOutsideClicks: false,
      ));
      if (_onStop != onStop) {
        await window.close();
        return false;
      }
      _banner = window;
      _changes = _displays.changes.listen(_follow);
      _computerChanges = _computer.changes.listen(_followComputer);
      _placeBanner();
      await window.setClickable([_barInWindow]);
      await window.show();
      return _onStop == onStop;
    } on Exception {
      await close();
      return false;
    }
  }

  void stop() => _onStop?.call();

  /// The banner is in the middle of its window.
  void bannerMeasured(double width, double height) {
    _bar = (width: width, height: height);
    _placeBanner();
    unawaited(
      _banner
          ?.setClickable([_barInWindow])
          .onError<FloatingWindowFailure>((_, _) {}),
    );
  }

  void holdBanner() => _grip = _barOnDisplay;

  /// How far from where it was held.
  void dragBanner(double dx, double dy) {
    final grip = _grip;
    final display = _display;
    if (grip == null || display == null) return;
    _spot = spotOf((
      left: grip.left + dx,
      top: grip.top + dy,
      right: grip.right + dx,
      bottom: grip.bottom + dy,
    ), display.free);
    _placeBanner();
  }

  void _follow(DisplayLayout layout) {
    _display = layout.find(_display!.id);
    _grip = null;
    _placeBanner();
  }

  void _placeBanner() {
    if (_display != null) _banner?.moveTo(_bannerCenter);
  }

  DisplayArea get _barOnDisplay => placeBar(
    _spot,
    width: _bar.width,
    height: _bar.height,
    area: _display!.free,
  );

  DisplayPlace get _bannerCenter => _centerOf(_barOnDisplay);

  ClickableBox get _barInWindow => ClickableBox(
    left: (_widest - _bar.width) / 2,
    top: (_bannerHeight - _bar.height) / 2,
    width: _bar.width,
    height: _bar.height,
    cornerRadius: _bar.height / 2,
  );

  DisplayPlace _centerOf(DisplayArea area) => (
    display: _display!.id,
    point: (x: (area.left + area.right) / 2, y: (area.top + area.bottom) / 2),
  );

  @override
  Future<QuestionView> showQuestion(PilotQuestion question) {
    final shown = ShownQuestion(
      number: ++_questions,
      title: question.title,
      isAtTop: question.isAtTop,
    );
    _question.value = shown;
    final shownView = _view = Completer();
    _answer = Completer();
    final view = _cardWork.then((_) => _openCard(shownView));
    _cardWork = view;
    return view;
  }

  Future<QuestionView> _openCard(Completer<QuestionView> view) async {
    await _closeCard();
    if (_view != view || _banner == null) return .nothing;
    _isWhole = null;
    _isUncovered = false;
    final free = _display!.free;
    final room = roomBeside(_barOnDisplay, free);
    final width = math.min(_widest, free.right - free.left);
    try {
      final window = _card = await _windows.open((
        window: AppWindow.pilotQuestion,
        width: width,
        height: room.bottom - room.top,
        center: _centerOf(room),
        clickable: const [],
        mayTakeFocus: false,
        hiddenFromPictures: false,
        reportsOutsideClicks: false,
      ));
      if (_view != view) return .nothing;
      await window.show();
      final computer = await _computer.state();
      if (_view != view) return .nothing;
      _question.value = _question.value!._with(isShown: true);
      _followComputer(computer);
      return await view.future.timeout(_longestOpening);
    } on Exception {
      return .nothing;
    }
  }

  /// The card has its place in its window, and [isWhole] if all of it fits.
  void cardPlaced(ClickableBox area, {required bool isWhole}) {
    unawaited(
      _cardWork.then(
        (_) => _card
            ?.setClickable([area])
            .onError<FloatingWindowFailure>((_, _) {}),
      ),
    );
    _isWhole = isWhole;
    _lookAtCard();
  }

  /// Its window is open and not completely covered.
  void cardUncovered({required bool isUncovered}) {
    _isUncovered = isUncovered;
    _lookAtCard();
  }

  void _followComputer(ComputerState state) {
    _isScreenSeen = !state.isLocked && !state.isScreenOff;
    _lookAtCard();
  }

  /// Once shown, the user must be able to see it until the end, because no
  /// answer means yes.
  void _lookAtCard() {
    final view = _view;
    // Before, this is still about the last card.
    if (view == null || !_question.value!.isShown) return;
    final isSeen = _isUncovered && _isScreenSeen;
    if (view.isCompleted) {
      if (!isSeen) answer(mayGoOn: false);
    } else if (_isWhole case final isWhole? when isSeen) {
      view.complete(isWhole ? .whole : .cutOff);
    }
  }

  void answer({required bool mayGoOn}) {
    if (_answer case final answer? when !answer.isCompleted) {
      answer.complete(mayGoOn);
    }
  }

  @override
  Future<bool> awaitAnswer() => _answer?.future ?? Future.syncValue(false);

  @override
  void sayOnQuestion(String text) =>
      _question.value = _question.value?._with(consequence: text);

  @override
  Future<void> cancelConfirm() {
    answer(mayGoOn: false);
    if (_view case final view? when !view.isCompleted) view.complete(.nothing);
    _view = null;
    return _cardWork = _cardWork.then((_) => _closeCard());
  }

  Future<void> _closeCard() async {
    final card = _card;
    _card = null;
    if (_view == null) _question.value = null;
    await _leave(card);
  }

  @override
  void castMagic() => _castMagic();

  @override
  Future<void> close() async {
    _onStop = null;
    _grip = null;
    final banner = _banner;
    _banner = null;
    await _changes?.cancel();
    _changes = null;
    await _computerChanges?.cancel();
    _computerChanges = null;
    await cancelConfirm();
    await _leave(banner);
  }

  Future<void> _leave(FloatingWindow? window) async {
    try {
      await window?.hide();
      await window?.close();
    } on FloatingWindowFailure {
      // It is gone already.
    }
  }
}
