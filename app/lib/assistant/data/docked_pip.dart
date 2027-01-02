import 'dart:async';

import 'package:apollo/assistant/data/bubble_path.dart';
import 'package:apollo/assistant/data/drop_target.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/data/pip_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/shared/native/floating_dock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

/// The mouse since it came down on Pip. Its points are seen from the display
/// area that he is in. `came` is where it came down in his window, which stays
/// true while that moves.
typedef _Grip = ({Offset came, DisplayPoint start, VelocityTracker velocity});

/// His way home from the sheet. `from` is on the display that he rests on.
typedef _Flight = ({DisplayPoint from, double size, Duration elapsed});

/// Where Pip rests, with room for something beside him.
typedef PipSeat = ({DisplayPlace center, PipEdge edge});

/// Pip at the edge of a display. He pops up and away, and the user can drag,
/// flick and catch him, or drop him on the X. He can also go [away] into the
/// sheet and come back.
final class DockedPip({
  required final Displays _displays,
  required final PipWindow _window,
  required final Pip _pip,
  required final DropTarget _target,
  required final PipPlaceStore _store,
  required final void Function() _onTap,

  /// He went into the X and is gone already.
  required final void Function() _onDropped,
}) {
  this {
    _displays.changes.listen(_followLayout);
  }

  /// Whether the X also hangs up.
  bool hangsUp = false;

  /// Without animations, he is where he goes at once.
  bool get isAnimated => _isAnimated;
  bool _isAnimated = true;
  set isAnimated(bool isAnimated) {
    if (isAnimated == _isAnimated) return;
    _isAnimated = isAnimated;
    if (!_isOpen) return;
    _dock!.animate(isAnimated: isAnimated);
    if (!isAnimated) _flight = null;
    _apply();
  }

  final _seat = ValueNotifier<PipSeat?>(null);
  late PipPlace _place;
  FloatingDock? _dock;
  late DisplayLayout _layout;
  late Display _display;
  bool _isWanted = false;
  bool _isOpen = false;

  /// In the sheet or on his way there, so the sheet says where he is.
  bool _isAway = false;
  bool get isAway => _isAway;
  _Flight? _flight;
  Timer? _leaving;
  _Grip? _grip;
  bool _wasDragged = false;
  int _captures = 0;
  int? _frame;
  Duration? _lastFrame;

  /// Null while the user moves him, and while he isn't there or about to go.
  ValueListenable<PipSeat?> get seat => _seat;

  /// Throws a [FloatingWindowFailure].
  Future<void> show() async {
    _isWanted = true;
    if (_leaving != null) {
      _stay();
      return;
    }
    if (_isOpen || !await _prepare(isAway: false)) return;
    if (isAnimated) _pip.pop(.up);
    await _openWindow(_center);
  }

  /// False if he isn't wanted any more.
  Future<bool> _prepare({required bool isAway}) async {
    final dock = _dock ?? await _createDock();
    _layout = await _displays.layout();
    if (!_isWanted || _isOpen) return false;
    _isOpen = true;
    _isAway = isAway;
    dock.animate(isAnimated: isAnimated);
    _enter(_layout.find(_place.display ?? _layout.main.id));
    return true;
  }

  Future<void> _openWindow(DisplayPlace center) async {
    try {
      await _window.open(center);
    } on FloatingWindowFailure {
      _isOpen = false;
      _isAway = false;
      rethrow;
    }
  }

  /// From here on, [moveTo] says where he is. Returns where that is now, seen
  /// from [display], or null when he isn't on the screen.
  ({DisplayPoint center, double size})? away({required String display}) {
    if (!_isOpen) return null;
    if (_leaving != null) {
      unawaited(_close());
      return null;
    }
    final from = _window.center;
    _isAway = true;
    _flight = null;
    _grip = null;
    _stopFrames();
    final dock = _dock!;
    final (:width, :height) = _display.freeSize;
    dock.enter(width: width, height: height);
    _remember(dock);
    _target.hide();
    _seat.value = null;
    _pip.turnFrom(null);
    return (
      center: _layout.translate(from, to: display).point,
      size: _pip.size,
    );
  }

  void moveTo(DisplayPlace center, {required double size}) {
    if (!_isAway || !_isOpen) return;
    _window.moveTo(center);
    _pip.size = size;
  }

  /// The sheet shows him now. His window stays, so that he can be back in it
  /// at once.
  void settleAway() => _window.leaveEmpty();

  /// Gets his window ready at [center], where the sheet still shows him. False
  /// when that can't be.
  Future<bool> prepareReturn(DisplayPlace center) async {
    _isWanted = true;
    try {
      if (!_isOpen) {
        if (!await _prepare(isAway: true)) return false;
        await _openWindow(center);
      }
    } on Exception {
      return false;
    }
    return _isAway && _isOpen;
  }

  /// From wherever he is now.
  void flyHome() {
    if (!_isAway || !_isOpen) return;
    _isAway = false;
    _window.takeClicks();
    if (isAnimated) {
      _flight = (
        from: _layout.translate(_window.center, to: _display.id).point,
        size: _pip.size,
        elapsed: Duration.zero,
      );
    }
    _apply();
  }

  void hide() {
    _isWanted = false;
    if (!_isOpen || _leaving != null) return;
    letGo();
    if (_dock!.isDragged || !isAnimated) {
      unawaited(_close());
      return;
    }
    _seat.value = null;
    // Doesn't wait for his last frame, which never comes if the screen turns
    // off meanwhile.
    _leaving = Timer(_pip.pop(.away), () => unawaited(_close()));
  }

  /// Nobody can see him any more, so the end of a press may never come.
  void letGo() {
    final grip = _grip;
    if (grip == null) return;
    _grip = null;
    _dock!.touch(.cancel, grip.start.x, grip.start.y);
    _apply();
  }

  void _stay() {
    _leaving?.cancel();
    _leaving = null;
    _pip.pop(.up);
    _isAway ? flyHome() : _apply();
  }

  Future<FloatingDock> _createDock() async {
    final place = await _store.load();
    _place = place;
    return _dock ??= FloatingDock(place.dock);
  }

  /// Without popping away, as when he went down with the sheet.
  Future<void> vanish() {
    _isWanted = false;
    return _close();
  }

  /// He stays popped away until his window is, or he would show once more.
  Future<void> _close() async {
    _leaving?.cancel();
    _leaving = null;
    _isOpen = false;
    _isAway = false;
    _flight = null;
    _seat.value = null;
    _grip = null;
    _wasDragged = false;
    _stopFrames();
    await Future.wait([_window.close(), _target.close()]);
    if (_isOpen) return;
    _pip
      ..pop(null)
      ..settleLive();
  }

  DisplayPlace get _center => _onDisplay((x: _dock!.x, y: _dock!.y));

  DisplayPlace _onDisplay(DisplayPoint point) => (
    display: _display.id,
    point: (x: _display.free.left + point.x, y: _display.free.top + point.y),
  );

  void _enter(Display display) {
    _display = display;
    _grip = null;
    _flight = null;
    final (:width, :height) = display.freeSize;
    _dock!.enter(width: width, height: height);
    _apply();
  }

  /// A drag goes on unless its own display has changed.
  void _followLayout(DisplayLayout layout) {
    if (!_isOpen) return;
    _layout = layout;
    final display = layout.find(
      _dock!.isDragged ? _display.id : _place.display ?? layout.main.id,
    );
    if (display != _display) _enter(display);
  }

  void onPointer(PointerEvent event) {
    final dock = _dock;
    if (dock == null || !_isOpen || _isAway || _leaving != null) return;
    switch (event) {
      case PointerDownEvent(buttons: kPrimaryButton):
        _pip.touch();
        if (_flight != null) _catch(dock);
        final start = (
          x: dock.x + event.position.dx - Pip.reach,
          y: dock.y + event.position.dy - Pip.reach,
        );
        _grip = (
          came: event.position,
          start: start,
          velocity: VelocityTracker.withKind(event.kind)
            ..addPosition(event.timeStamp, event.position),
        );
        dock.touch(.down, start.x, start.y);
      case PointerMoveEvent():
        final grip = _grip;
        if (grip == null) return;
        grip.velocity.addPosition(event.timeStamp, event.position);
        if (dock.isDragged) _followToDisplay(event);
        final (:x, :y) = _mouse(event)!;
        dock.touch(.move, x, y);
      case PointerUpEvent():
        final mouse = _mouse(event);
        if (mouse == null) return;
        final speed = _grip!.velocity.getVelocity().pixelsPerSecond;
        _grip = null;
        final isTap = dock.touch(
          .up,
          mouse.x,
          mouse.y,
          speedX: speed.dx,
          speedY: speed.dy,
        );
        if (isTap) _onTap();
      case PointerCancelEvent():
        final mouse = _mouse(event);
        if (mouse == null) return;
        _grip = null;
        dock.touch(.cancel, mouse.x, mouse.y);
      default:
        return;
    }
    _apply();
  }

  void _catch(FloatingDock dock) {
    _flight = null;
    final (:x, :y) = _window.center.point;
    dock.flyHome((x: x - _display.free.left, y: y - _display.free.top));
  }

  DisplayPoint? _mouse(PointerEvent event) => switch (_grip) {
    (:final came, :final start, velocity: _) => (
      x: start.x + event.position.dx - came.dx,
      y: start.y + event.position.dy - came.dy,
    ),
    null => null,
  };

  /// The display under the mouse is the one whose edges and X count.
  void _followToDisplay(PointerEvent event) {
    final grip = _grip!;
    final mouse = _mouse(event)!;
    final seen = _layout.locate(_onDisplay(mouse));
    if (seen.display == _display.id) return;
    _display = _layout.find(seen.display);
    final dx = seen.point.x - _display.free.left - mouse.x;
    final dy = seen.point.y - _display.free.top - mouse.y;
    _grip = (
      came: grip.came,
      start: (x: grip.start.x + dx, y: grip.start.y + dy),
      velocity: grip.velocity,
    );
    final (:width, :height) = _display.freeSize;
    _dock!.cross(width: width, height: height, dx: dx, dy: dy);
  }

  void _apply() {
    if (_isAway) return;
    final dock = _dock!;
    if (dock.isGone) {
      _isWanted = false;
      unawaited(_close());
      _onDropped();
      return;
    }
    final (:center, :size) = _flying ?? (center: _center, size: dock.size);
    _window.moveTo(center);
    if (_pip.size != size) _pip.size = size;
    final edge = dock.place.rightEdge ? PipEdge.right : PipEdge.left;
    _pip.turnFrom(edge);
    final isMoving = dock.isDragged || _flight != null || _leaving != null;
    _seat.value = isMoving ? null : (center: center, edge: edge);
    _showTarget(dock);
    if (dock.captures > _captures) _window.giveFeedback();
    _captures = dock.captures;
    _remember(dock);
    dock.isMoving || _flight != null ? _awaitFrame() : _stopFrames();
  }

  ({DisplayPlace center, double size})? get _flying {
    final flight = _flight;
    if (flight == null) return null;
    final (:from, :size, :elapsed) = flight;
    final path = BubblePath(
      elapsed.inMicroseconds / BubblePath.time.inMicroseconds,
    );
    final (:display, point: to) = _center;
    return (
      center: (
        display: display,
        point: (x: path.x(from.x, to.x), y: path.y(from.y, to.y)),
      ),
      size: path.size(size, 1),
    );
  }

  void _advanceFlight(Duration time) {
    final flight = _flight;
    if (flight == null) return;
    final elapsed = flight.elapsed + time;
    _flight = elapsed >= BubblePath.time
        ? null
        : (from: flight.from, size: flight.size, elapsed: elapsed);
  }

  void _showTarget(FloatingDock dock) {
    if (dock.reveal == 0) return _target.hide();
    _target.show(_onDisplay((x: dock.targetX, y: dock.targetY)), (
      reveal: dock.reveal,
      isCaptured: dock.isCaptured,
      hangsUp: hangsUp,
    ));
  }

  /// Where he rests after a drag.
  void _remember(FloatingDock dock) {
    if (dock.isDragged) {
      _wasDragged = true;
    } else if (_wasDragged) {
      _wasDragged = false;
      _place = (display: _display.id, dock: dock.place);
      unawaited(_store.save(display: _display.id, dock: dock.place));
    }
  }

  void _awaitFrame() =>
      _frame ??= SchedulerBinding.instance.scheduleFrameCallback(_advance);

  void _stopFrames() {
    if (_frame case final frame?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _frame = null;
    _lastFrame = null;
  }

  void _advance(Duration now) {
    _frame = null;
    final last = _lastFrame ?? now;
    _lastFrame = now;
    _advanceFlight(now - last);
    _dock!.advance(now - last);
    _apply();
  }
}

extension on Display {
  ({double width, double height}) get freeSize =>
      (width: free.right - free.left, height: free.bottom - free.top);
}
