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
  BubbleLook? _live;
  bool _isOn = false;
  bool _hasStarted = false;

  /// How often he changed what is stored.
  int _stores = 0;
  bool _isOut = false;
  bool _isChangingHat = false;

  /// It tells once more that it opened when the shortcut ends a call in it.
  bool _isSheetOpen = false;

  /// Dropped on the X, but the call hasn't ended yet.
  bool _isHangingUp = false;

  /// The one he is on, or null while he isn't out.
  String? get display => _isOut ? window.display : null;

  /// Whether Hermes may still look at the screen without the sheet, which is
  /// until it is done if the user dismissed him meanwhile.
  bool get holdsChat {
    final frame = _frame;
    return _isOn &&
        frame != null &&
        figure.holdsChat(
          isLive: frame.live != null,
          keepsChat: _keepsChat,
          isWorking: _isWorking && frame.title != null,
        );
  }

  /// Nothing of him is there before he is first turned on.
  void turn({required bool on}) {
    if (on && !_isOn && _hasStarted) _setDismissed(isDismissed: false);
    _isOn = on;
    if (on && !_hasStarted) {
      _hasStarted = true;
      _sheet
        ..sendPipOff = _comeOut
        ..onGone = (() => unawaited(_sheetGone()))
        ..prepare = _prepare
        ..isInCall = (() => _frame?.live != null)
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
    if (frame.live != null && !wasLive) _setDismissed(isDismissed: false);
    if (frame.live == null && _isHangingUp) return _dismiss();
    _update();
  }

  /// Once dismissed, he stays away until the assistant is used again.
  void _setDismissed({required bool isDismissed}) {
    if (!figure.dismiss(isDismissed: isDismissed)) return;
    _stores++;
    unawaited(_bubble.setDismissed(isDismissed: isDismissed));
  }

  void _setPinned({required bool isPinned}) {
    if (!figure.pin(isPinned: isPinned)) return;
    _stores++;
    unawaited(_bubble.setPinned(isPinned: isPinned));
  }

  /// He waits for the user after the sheet led to Apollo.
  void stay() {
    _setPinned(isPinned: true);
    _update();
  }

  /// A click on him opens what waits for the user. Without him on the screen,
  /// the shortcut opens a new chat.
  Future<AssistantOpened> _prepare({required bool resume}) async {
    try {
      await _read();
    } on Object {
      // The sheet opens even if he can't remember anything.
      return AssistantOpened(resume: resume);
    }
    final opening = AssistantOpened(
      resume: resume,
      startsOver: !resume && !_belongsHere,
      conversationId: resume ? figure.chat : null,
    );
    if (!resume) _setPinned(isPinned: false);
    return opening;
  }

  void _follow(AssistantEvent event) {
    switch (event) {
      case AssistantOpened() when !_isSheetOpen:
        _isSheetOpen = true;
        _setDismissed(isDismissed: false);
        figure.assistantOpens(DateTime.now());
        unawaited(_changeHat());
      case AssistantClosed():
        _isSheetOpen = false;
        // What the sheet showed last may be new.
        unawaited(_read());
      case AssistantDismissed():
        _setDismissed(isDismissed: true);
      case BubbleTouched(gesture: .hangUp):
        _setDismissed(isDismissed: false);
        _setPinned(isPinned: true);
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
    _setDismissed(isDismissed: true);
    unawaited(_sheet.dismiss());
  }

  Future<void> _read() async {
    final stores = _stores;
    final stored = await _bubble.stored();
    // That may be older than what he knows. He hears when he can read again.
    if (stores != _stores) return;
    final hat = figure.recall(stored, DateTime.now());
    _update();
    unawaited(_wear(hat));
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
    // What is new elsewhere doesn't matter in the sheet.
    figure.work(isWorking: _isWorking, isInSheet: _sheet.isOpen);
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

  bool get _isWorking => _frame?.mood == AssistantMood.working;

  /// The agent may have another name by now.
  void describe() {
    final name = _agentName();
    description.value = switch (_frame?.live) {
      final live? => '$name ${callDescription(live)}',
      null => figure.describe(name, _frame?.title, isWorking: _isWorking),
    };
  }

  /// A call never goes without him.
  bool get _belongsHere {
    if (!_isOn || _isHangingUp) return false;
    return figure.belongs(isLive: _frame?.live != null, keepsChat: _keepsChat);
  }

  bool get _keepsChat => switch (_frame) {
    final frame? => frame.keepsBubble && frame.title != null,
    null => false,
  };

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
