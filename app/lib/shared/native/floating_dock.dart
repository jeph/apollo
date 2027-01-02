import 'dart:ffi';
import 'dart:typed_data';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/shared/native/apollo_shared.dart';

@Native<Pointer<Void> Function(Bool, Float)>(
  symbol: 'apollo_dock_create',
  assetId: apolloShared,
  isLeaf: true,
)
external Pointer<Void> _create(bool rightEdge, double verticalPosition);

@Native<Void Function(Pointer<Void>, Bool)>(
  symbol: 'apollo_dock_animate',
  assetId: apolloShared,
  isLeaf: true,
)
external void _animate(Pointer<Void> dock, bool isAnimated);

@Native<Void Function(Pointer<Void>, Float, Float)>(
  symbol: 'apollo_dock_enter',
  assetId: apolloShared,
  isLeaf: true,
)
external void _enter(Pointer<Void> dock, double width, double height);

@Native<Void Function(Pointer<Void>, Float, Float, Float, Float)>(
  symbol: 'apollo_dock_cross',
  assetId: apolloShared,
  isLeaf: true,
)
external void _cross(
  Pointer<Void> dock,
  double width,
  double height,
  double dx,
  double dy,
);

@Native<Void Function(Pointer<Void>, Float, Float)>(
  symbol: 'apollo_dock_fly_home',
  assetId: apolloShared,
  isLeaf: true,
)
external void _flyHome(Pointer<Void> dock, double x, double y);

@Native<Bool Function(Pointer<Void>, Int32, Float, Float, Float, Float)>(
  symbol: 'apollo_dock_touch',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _touch(
  Pointer<Void> dock,
  int phase,
  double x,
  double y,
  double speedX,
  double speedY,
);

@Native<Void Function(Pointer<Void>, Float)>(
  symbol: 'apollo_dock_advance',
  assetId: apolloShared,
  isLeaf: true,
)
external void _advance(Pointer<Void> dock, double seconds);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(
  symbol: 'apollo_dock_state',
  assetId: apolloShared,
  isLeaf: true,
)
external int _state(Pointer<Void> dock, Pointer<Float> into, int room);

@Native<Int32 Function(Bool, Bool, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_drop_hint',
  assetId: apolloShared,
  isLeaf: true,
)
external int _dropHint(
  bool hangsUp,
  bool isCaptured,
  Pointer<Uint16> into,
  int room,
);

/// What the X says under it.
String dropHint({required bool hangsUp, required bool isCaptured}) =>
    readKotlinText(
      (into) => _dropHint(hangsUp, isCaptured, into.address, into.length),
    );

/// In the order of Kotlin's `TouchPhase`.
enum TouchPhase { down, move, up, cancel }

/// Where a bubble rests. `verticalPosition` goes from 0 at the top to 1 at
/// the bottom.
typedef DockPlace = ({bool rightEdge, double verticalPosition});

/// A bubble that rests at the edge of a display, and that the user can drag,
/// flick, catch and drop on an X. Everything is in logical pixels from the top
/// left corner of the part of the display that it can rest in.
final class FloatingDock extends KotlinObject {
  new(DockPlace place)
    : super(() => _create(place.rightEdge, place.verticalPosition));

  final _numbers = Float32List(13);

  double get x => _numbers[0];
  double get y => _numbers[1];

  /// Shrinks from 1 while the bubble goes into the X.
  double get size => _numbers[2];
  double get targetX => _numbers[3];
  double get targetY => _numbers[4];

  /// How much of the X is there, up to 1.
  double get reveal => _numbers[5];
  bool get isCaptured => _numbers[6] != 0;

  /// How often the bubble came into the X, which the user should feel.
  int get captures => _numbers[7].toInt();

  /// Where it rests, or goes now.
  DockPlace get place =>
      (rightEdge: _numbers[8] != 0, verticalPosition: _numbers[9]);
  bool get isDragged => _numbers[10] != 0;

  /// It changes with time and needs [advance] for each frame.
  bool get isMoving => _numbers[11] != 0;

  /// It went into the X. Only [enter] brings it back.
  bool get isGone => _numbers[12] != 0;

  /// Without animations, it is where it goes at once.
  void animate({required bool isAnimated}) =>
      _change(() => _animate(handle, isAnimated));

  /// Docks it at once in an area of this size.
  void enter({required double width, required double height}) =>
      _change(() => _enter(handle, width, height));

  /// The user dragged it into the area of another display. Every point and
  /// touch counts this much more from there.
  void cross({
    required double width,
    required double height,
    required double dx,
    required double dy,
  }) => _change(() => _cross(handle, width, height, dx, dy));

  /// It flies home from here, where the user can catch it.
  void flyHome(DisplayPoint from) =>
      _change(() => _flyHome(handle, from.x, from.y));

  /// Returns whether this ended a tap. The points can start anywhere that
  /// doesn't move, and the speeds, in logical pixels per second, only count
  /// for [TouchPhase.up].
  bool touch(
    TouchPhase phase,
    double x,
    double y, {
    double speedX = 0,
    double speedY = 0,
  }) => _change(() => _touch(handle, phase.index, x, y, speedX, speedY));

  void advance(Duration time) =>
      _change(() => _advance(handle, time.inMicroseconds / 1e6));

  T _change<T>(T Function() change) {
    final result = callKotlin(change);
    callKotlin(() => _state(handle, _numbers.address, _numbers.length));
    return result;
  }
}
