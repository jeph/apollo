import 'dart:async';

import 'package:apollo/assistant/data/docked_pip.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/shared/native/open_side.dart';
import 'package:flutter/foundation.dart';

/// A bit more than the buttons take to fold in, so that the last picture is
/// empty.
const _goneAfter = Duration(milliseconds: 200);

typedef _Place = ({DisplayPlace center, double width, double height});

/// Opens and closes the window beside Pip, which has the buttons of a Live call
/// and the questions of Hermes.
final class DesktopCallSide({
  required final FloatingWindows _windows,
  required final Displays _displays,
  required final ValueListenable<PipSeat?> _seat,
  required final void Function(AssistantEvent event) _tell,
}) {
  this {
    _seat.addListener(_followPip);
  }

  final _open = OpenSide();
  final _side = ValueNotifier<BubbleSide?>(null);
  AssistantFrame? _frame;
  Timer? _leaving;

  /// Where the window belongs, or null when it should be closed.
  _Place? _place;
  bool _isWanted = false;
  bool _isSettling = false;

  _Place? _openPlace;
  FloatingWindow? _window;
  bool _isShown = false;
  int _showings = 0;
  List<ClickableArea> _clickable = const [];

  ValueListenable<BubbleSide?> get side => _side;

  void render(AssistantFrame frame) {
    _frame = frame;
    if (frame.live == null) _open.closeButtons();
    unawaited(_update());
  }

  void toggleButtons() {
    _open.toggleButtons();
    unawaited(_update());
  }

  void choose(BubbleGesture gesture) {
    _closeButtons();
    _tell(BubbleTouched(gesture));
  }

  void answer(LiveApproval approval, String choice) =>
      _tell(ApprovalAnswered(promptId: approval.promptId, choice: choice));

  /// Clicks beside [area] go to the app behind the window.
  void showAt(ClickableBox area) {
    _clickable = [area];
    unawaited(
      _window
          ?.setClickable(_clickable)
          .onError<FloatingWindowFailure>((_, _) {}),
    );
  }

  void _closeButtons() {
    _open.closeButtons();
    unawaited(_update());
  }

  void _followPip() =>
      _seat.value == null ? _closeButtons() : unawaited(_update());

  Future<void> _update() async {
    final seat = _seat.value;
    final content = _findContent();
    if (seat == null || content == null) return _leave();

    final DisplayLayout layout;
    try {
      layout = await _displays.layout();
    } on Exception {
      return;
    }
    if (_seat.value != seat || _findContent() != content) return;
    _leaving?.cancel();
    _leaving = null;
    final isOnRight = seat.edge == PipEdge.right;
    final DisplayPlace(:display, :point) = seat.center;
    final (:left, :top, :width, :height) = cardRoom(
      layout.find(display).free,
      bubble: point.y,
      isOnRight: isOnRight,
    );
    _side.value = (
      content: content,
      showings: _showings,
      isBubbleOnRight: isOnRight,
      bubble: point.y - top,
    );
    _place = (
      center: (
        display: display,
        point: (x: left + width / 2, y: top + height / 2),
      ),
      width: width,
      height: height,
    );
    _isWanted = true;
    await _settle();
  }

  BesideBubble? _findContent() {
    final frame = _frame;
    final live = frame?.live;
    if (frame == null || live == null) return null;
    return switch (_open.follow(frame.approval?.promptId)) {
      .buttons => ButtonsBesideBubble(
        callButtons(isChatOn: frame.isChatOn, isMuted: live.isMuted),
      ),
      .question => QuestionBesideBubble(frame.approval!),
      null => null,
    };
  }

  /// The buttons fold in first, unless Pip moves away from them.
  void _leave() {
    final side = _side.value;
    if (side == null) return;
    if (side.content != null) {
      _side.value = (
        content: null,
        showings: _showings,
        isBubbleOnRight: side.isBubbleOnRight,
        bubble: side.bubble,
      );
      _leaving = Timer(_goneAfter, _hide);
    }
    if (_seat.value == null || _leaving == null) _hide();
  }

  void _hide() {
    _leaving?.cancel();
    _leaving = null;
    _isWanted = false;
    if (_frame?.live == null) _place = null;
    unawaited(_settle());
  }

  /// Brings the window to what is wanted, which can change while it opens.
  Future<void> _settle() async {
    if (_isSettling) return;
    _isSettling = true;
    try {
      while (await _takeStep()) {}
    } on FloatingWindowFailure {
      _window = null;
      _openPlace = null;
      _isShown = false;
    } finally {
      _isSettling = false;
    }
  }

  Future<bool> _takeStep() async {
    final place = _place;
    final window = _window;
    final now = _openPlace;
    if (window == null || now == null) {
      if (place == null || !_isWanted) return false;
      await _openWindow(place);
      return true;
    }
    if (_isShown && !_isWanted) {
      _isShown = false;
      await window.hide();
      return true;
    }
    if (place == null ||
        place.width != now.width ||
        place.height != now.height) {
      _window = null;
      _openPlace = null;
      _isShown = false;
      await window.hide();
      await window.close();
      return true;
    }
    if (place != now) window.moveTo((_openPlace = place).center);
    if (_isWanted && !_isShown) {
      _isShown = true;
      await window.show();
      _countShowing();
      return true;
    }
    return false;
  }

  /// A question takes no clicks at first, which only counts from here.
  void _countShowing() {
    final (:content, :isBubbleOnRight, :bubble, showings: _) = _side.value!;
    _side.value = (
      content: content,
      showings: ++_showings,
      isBubbleOnRight: isBubbleOnRight,
      bubble: bubble,
    );
  }

  Future<void> _openWindow(_Place place) async {
    final window = await _windows.open((
      window: AppWindow.beside,
      width: place.width,
      height: place.height,
      center: place.center,
      clickable: _clickable,
      mayTakeFocus: false,
      reportsOutsideClicks: true,
      hiddenFromPictures: false,
    ));
    _window = window;
    _openPlace = place;
    window.outsideClicks.listen((_) => _closeButtons());
    await window.setClickable(_clickable);
  }
}
