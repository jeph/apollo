import 'dart:async';

import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/pip_window.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

const _overhang = 5;

/// How far down the edge he waits.
const _height = 0.7;

/// Dresses Pip as the app and its settings say, and shows him while he belongs
/// on the screen.
final class DesktopPip({
  required final FloatingWindows _windows,
  required final Displays _displays,
  required final AssistantBubbleRepository _bubble,
  required final DesktopSheet _sheet,
  required final DrawingShaders _shaders,
  required final String Function() _agentName,
}) {
  late final figure = Pip();
  late final player = KotlinPlayer(drawing: figure, shaders: _shaders);
  late final window = PipWindow(
    windows: _windows,
    displays: _displays,
    pip: figure,
  );

  /// False while nobody can see him, as on a screen that is off.
  final isVisible = ValueNotifier<bool>(true);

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
  bool _isSheetOpen = false;
  bool _isChangingHat = false;

  /// Nothing of him is there before he is first turned on.
  void turn({required bool on}) {
    _isOn = on;
    if (on) _isDismissed = false;
    if (on && !_hasStarted) {
      _hasStarted = true;
      _sheet.events.listen(_follow);
      _bubble.changes.listen((_) => unawaited(_read()));
      unawaited(_read());
    }
    _update();
  }

  void render(AssistantFrame frame) {
    final wasLive = _frame?.live != null;
    _frame = frame;
    if (frame.live != null && !wasLive) _isDismissed = false;
    _update();
  }

  /// Once dismissed, he stays away until the assistant is used again.
  void _follow(AssistantEvent event) {
    switch (event) {
      case AssistantOpened():
        _isSheetOpen = true;
        _isDismissed = false;
        figure.assistantOpens(DateTime.now());
        unawaited(_changeHat());
      case AssistantClosed():
        _isSheetOpen = false;
      case AssistantDismissed():
        _isSheetOpen = false;
        _isDismissed = true;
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

  /// Where the user would miss it, he keeps his hat.
  bool _mayChangeHat(DateTime now) =>
      !(_isOut && _isSheetOpen) && figure.isHatDue(now, isSeen: _isOut);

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
  void onPointer(PointerEvent event) {
    if (event is PointerUpEvent) press();
  }

  void press() {
    figure.touch();
    unawaited(_sheet.open(resume: true).onError<AssistantFailure>((_, _) {}));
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
    final mood = switch ((isWorking, _news != .none)) {
      (true, true) => PipMood.workingUnread,
      (true, false) => PipMood.working,
      (false, true) => PipMood.unread,
      (false, false) => PipMood.resting,
    };
    if (mood != _mood) figure.feel(_mood = mood);
    final live = _frame?.live;
    if (live != _live) figure.live(_live = live);
    describe();
    if (_belongsHere == _isOut) return;
    _isOut = _belongsHere;
    unawaited(_isOut ? _show() : _hide());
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
    if (!_isOn) return false;
    final frame = _frame;
    if (frame?.live != null) return true;
    final keepsChat = frame != null && frame.keepsBubble && frame.title != null;
    return !_isDismissed && (_stays || keepsChat);
  }

  Future<void> _show() async {
    await _dressed.future;
    final display = (await _displays.layout()).main;
    if (!_isOut) return;
    final (:top, :right, :bottom, left: _) = display.free;
    figure.turnFrom(PipEdge.right);
    try {
      await window.open((
        display: display.id,
        point: (
          x: (right + _overhang - Pip.diameter / 2).roundToDouble(),
          y: (top + (bottom - top) * _height).roundToDouble(),
        ),
      ));
    } on FloatingWindowFailure {
      _isOut = false;
    }
  }

  Future<void> _hide() async {
    await window.close();
    if (!_isOut) figure.settleLive();
  }
}
