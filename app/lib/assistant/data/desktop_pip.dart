import 'dart:async';

import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/docked_pip.dart';
import 'package:apollo/assistant/data/drop_target.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/pip_handover.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/data/pip_window.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Dresses Pip as the app and its settings say, and shows him while he belongs
/// on the screen.
final class DesktopPip({
  required final FloatingWindows _windows,
  required final Displays _displays,
  required final AssistantBubbleRepository _bubble,
  required final DesktopSheet _sheet,
  required final PipPlaceStore _place,
  required final ComputerStateSource _computer,
  required final DrawingShaders _shaders,
  required final String Function() _agentName,
  required final double Function() _sheetPixelRatio,
}) {
  late final figure = Pip();
  late final player = KotlinPlayer(drawing: figure, shaders: _shaders);
  late final window = PipWindow(
    windows: _windows,
    displays: _displays,
    pip: figure,
  );
  late final dropTarget = DropTarget(_windows);
  late final _docked = DockedPip(
    displays: _displays,
    window: window,
    pip: figure,
    target: dropTarget,
    store: _place,
    onTap: _tap,
    onDropped: _drop,
  );

  late final handover = PipHandover(
    sheet: _sheet,
    docked: _docked,
    pip: figure,
    dressed: _dressed.future,
    sheetPixelRatio: _sheetPixelRatio,
  );

  /// What a click on him does during a call without its chat.
  void Function()? onCallTap;

  ValueListenable<PipSeat?> get seat => _docked.seat;

  /// What a screen reader says of him, in the words of Android's bubble.
  final description = ValueNotifier<String>('');
  final _dressed = Completer<void>();
  AssistantFrame? _frame;
  PipHat? _wanted;
  PipBedtime? _bedtime;
  PipMood? _mood;
  BubbleLook? _live;
  bool _isOn = false;
  bool _hasStarted = false;
  BubbleNews _news = .none;
  bool _stays = false;
  bool _isDismissed = false;
  bool _isOut = false;
  bool _isChangingHat = false;

  /// Dropped on the X, but the call hasn't ended yet.
  bool _isHangingUp = false;

  /// The one he is on, or null while he isn't out.
  String? get display => _isOut ? window.display : null;

  /// Nothing of him is there before he is first turned on.
  void turn({required bool on}) {
    _isOn = on;
    if (on) _isDismissed = false;
    if (on && !_hasStarted) {
      _hasStarted = true;
      _sheet
        ..sendPipOff = _comeOut
        ..onGone = (() => unawaited(_sheetGone()))
        ..events.listen(_follow);
      _bubble.changes.listen((_) => unawaited(_read()));
      unawaited(_read());
      _computer.changes.listen(_rest);
      unawaited(_computer.state().then(_rest));
    }
    _update();
  }

  void _rest(ComputerState computer) {
    final isSeen = !computer.isLocked && !computer.isScreenOff;
    final isAnimated = isSeen && !computer.reducesMotion;
    figure.follow((
      isAnimated: isAnimated,
      savesPower: computer.savesPower,
      isLocked: computer.isLocked,
    ));
    if (!isSeen) _docked.letGo();
    _docked.isAnimated = isAnimated;
    handover.show(isSeen: isSeen);
  }

  void render(AssistantFrame frame) {
    final wasLive = _frame?.live != null;
    _frame = frame;
    handover.follow(seat: frame.seat);
    if (frame.live != null && !wasLive) _isDismissed = false;
    if (frame.live == null && _isHangingUp) return _dismiss();
    _update();
  }

  /// Once dismissed, he stays away until the assistant is used again. He stays
  /// after a call that was hung up beside him.
  void _follow(AssistantEvent event) {
    switch (event) {
      case AssistantOpened(:final resume):
        _isDismissed = false;
        if (!resume) unawaited(_bubble.setPinned(pinned: false));
        figure.assistantOpens(DateTime.now());
        unawaited(_changeHat());
      case AssistantClosed():
        break;
      case AssistantDismissed():
        _isDismissed = true;
        unawaited(_bubble.setPinned(pinned: false));
      case BubbleTouched(gesture: BubbleGesture.hangUp):
        _isDismissed = false;
        _stays = true;
        unawaited(_bubble.setPinned(pinned: true));
      default:
        return;
    }
    _update();
  }

  /// Draws him for the widget that shows him.
  double? draw(Duration now, double refreshRate, double pixelRatio) {
    final rate = figure.draw(now, refreshRate, pixelRatio);
    // This comes last, as there may be no other frame once he stands still.
    if (_mayChangeHat(DateTime.now())) unawaited(_changeHat());
    return rate;
  }

  /// Where the user would miss it, he keeps his hat, and also while he is
  /// dragged or flies.
  bool _mayChangeHat(DateTime now) {
    final isBusy = _sheet.isOpen || seat.value == null;
    if (handover.isInSheet || (_isOut && isBusy)) return false;
    return figure.isHatDue(now, isSeen: _isOut);
  }

  /// He has no timer for it, so he never wakes the computer.
  Future<void> _changeHat() async {
    if (_isChangingHat) return;
    _isChangingHat = true;
    try {
      final now = DateTime.now();
      if (!_mayChangeHat(now)) return;
      PipHat next;
      // The user may take the next one away while it gets ready.
      do {
        next = figure.nextHat;
        await _load(next);
        if (!_mayChangeHat(now)) return;
      } while (figure.nextHat != next);
      final picked = figure.changeHat(isSeen: _isOut);
      _wanted = figure.hat;
      if (picked != null) await _bubble.changePipHat(picked, at: now);
    } finally {
      _isChangingHat = false;
    }
  }

  /// Skydive does something, which shows only while he is there.
  void castMagic() {
    if (_isOut) figure.cast();
  }

  /// What the pointer does on him.
  void onPointer(PointerEvent event) => _docked.onPointer(event);

  /// What a screen reader does on him.
  void press() {
    figure.touch();
    _tap();
  }

  void _tap() {
    final frame = _frame;
    if (frame?.live != null && !frame!.isChatOn) return onCallTap?.call();
    unawaited(_sheet.open(resume: true).onError<AssistantFailure>((_, _) {}));
  }

  /// Before the sheet slides out. Without anything to stay for, he goes down
  /// with it.
  Future<void> _comeOut() async {
    if (_belongsHere && await handover.sendHome()) _isOut = true;
  }

  Future<void> _sheetGone() async {
    final wasInSheet = handover.isInSheet;
    if (!await handover.end()) return;
    if (wasInSheet) {
      _isOut = false;
      player.clear();
    }
    _update();
  }

  void _drop() {
    _isOut = false;
    if (_frame?.live == null) return _dismiss();
    _isHangingUp = true;
    _sheet.tell(const BubbleTouched(.drop));
  }

  void _dismiss() {
    _isHangingUp = false;
    // The event only comes once an open sheet has slid out.
    _isDismissed = true;
    unawaited(_sheet.dismiss());
  }

  Future<void> _read() async {
    final bedtime = await _bubble.pipBedtime();
    if (bedtime != _bedtime) figure.sleepAt(_bedtime = bedtime);
    _news = await _bubble.news();
    _stays = await _bubble.stays();
    _update();
    final wishes = (
      usual: await _bubble.pipHat(),
      changed: await _bubble.pipHatChanged(),
      rotation: await _bubble.pipHatRotation(),
      birthday: await _bubble.birthday(),
      holidays: await _bubble.overridesHatOnHolidays(),
    );
    await _wear(figure.wish(wishes, DateTime.now()));
  }

  Future<void> _wear(PipHat hat) async {
    if (hat == _wanted) return;
    _wanted = hat;
    await _load(hat);
    if (hat != _wanted) return;
    figure.wear(hat);
    if (!_dressed.isCompleted) _dressed.complete();
  }

  Future<void> _load(PipHat hat) => Future.wait([
    _shaders.load(Pip.shaders),
    _shaders.load(Pip.shadersOf(hat), inPictures: true),
  ]);

  void _update() {
    if (!_hasStarted) return;
    final isWorking = _frame?.mood == AssistantMood.working;
    // What is new elsewhere doesn't matter in the sheet.
    final hasNews = _news != .none && !_sheet.isOpen;
    final mood = switch ((isWorking, hasNews)) {
      (true, true) => PipMood.workingUnread,
      (true, false) => PipMood.working,
      (false, true) => PipMood.unread,
      (false, false) => PipMood.resting,
    };
    if (mood != _mood) figure.feel(_mood = mood);
    final live = _frame?.live;
    if (live != _live) figure.live(_live = live);
    _docked.hangsUp = live != null;
    describe();
    // The sheet has him, or is about to.
    if (_sheet.isOpen || handover.isInSheet) return;
    if (_belongsHere == _isOut) return;
    _isOut = _belongsHere;
    _isOut ? unawaited(_show()) : _docked.hide();
  }

  /// The agent may have another name by now.
  void describe() {
    final name = _agentName();
    final news = _news == .question
        ? '$name, needs your answer'
        : '$name, something new';
    description.value = switch ((_frame?.live, _mood)) {
      (final live?, _) => '$name ${callDescription(live)}',
      (_, PipMood.unread) => news,
      (_, PipMood.workingUnread) => '$news, still working',
      (_, PipMood.working) => '${_frame?.title ?? name}, working',
      (_, _) => _frame?.title ?? name,
    };
  }

  /// A call never goes without him.
  bool get _belongsHere {
    if (!_isOn || _isHangingUp) return false;
    final frame = _frame;
    if (frame?.live != null) return true;
    final keepsChat = frame != null && frame.keepsBubble && frame.title != null;
    return !_isDismissed && (_stays || keepsChat);
  }

  Future<void> _show() async {
    await _dressed.future;
    if (!_isOut) return;
    // The sheet opened before he could be drawn.
    if (_sheet.isOpen || handover.isInSheet) {
      _isOut = false;
      return;
    }
    try {
      await _docked.show();
    } on FloatingWindowFailure {
      _isOut = false;
    }
  }
}
