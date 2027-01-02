import 'dart:ffi';

import 'package:apollo/assistant/domain/birthday.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/native/apollo_shared.dart';
import 'package:flutter/foundation.dart';

/// Where Kotlin has null.
const _nothing = -1;

@Native<Pointer<Void> Function()>(
  symbol: 'apollo_pip_create',
  assetId: apolloShared,
  isLeaf: true,
)
external Pointer<Void> _create();

@Native<Int32 Function()>(
  symbol: 'apollo_pip_diameter',
  assetId: apolloShared,
  isLeaf: true,
)
external int _diameter();

@Native<Int32 Function()>(
  symbol: 'apollo_pip_reach',
  assetId: apolloShared,
  isLeaf: true,
)
external int _reach();

@Native<Void Function(Pointer<Void>, Int32)>(
  symbol: 'apollo_pip_wear',
  assetId: apolloShared,
  isLeaf: true,
)
external void _wear(Pointer<Void> pip, int hat);

@Native<Int32 Function(Pointer<Void>)>(
  symbol: 'apollo_pip_hat',
  assetId: apolloShared,
  isLeaf: true,
)
external int _hat(Pointer<Void> pip);

@Native<Void Function(Pointer<Void>, Int64, Int32, Int32, Int32)>(
  symbol: 'apollo_pip_tell_time',
  assetId: apolloShared,
  isLeaf: true,
)
external void _tellTime(
  Pointer<Void> pip,
  int now,
  int year,
  int month,
  int day,
);

@Native<
  Int32 Function(
    Pointer<Void>,
    Pointer<Uint16>,
    Int32,
    Int64,
    Int32,
    Pointer<Uint16>,
    Int32,
    Pointer<Uint16>,
    Int32,
    Bool,
  )
>(symbol: 'apollo_pip_wish', assetId: apolloShared, isLeaf: true)
external int _wish(
  Pointer<Void> pip,
  Pointer<Uint16> usual,
  int usualLength,
  int changed,
  int every,
  Pointer<Uint16> leftOut,
  int leftOutLength,
  Pointer<Uint16> birthday,
  int birthdayLength,
  bool holidays,
);

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_pip_assistant_opens',
  assetId: apolloShared,
  isLeaf: true,
)
external void _assistantOpens(Pointer<Void> pip);

@Native<Bool Function(Pointer<Void>, Bool)>(
  symbol: 'apollo_pip_is_hat_due',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _isHatDue(Pointer<Void> pip, bool isSeen);

@Native<Int32 Function(Pointer<Void>)>(
  symbol: 'apollo_pip_next_hat',
  assetId: apolloShared,
  isLeaf: true,
)
external int _nextHat(Pointer<Void> pip);

@Native<Int32 Function(Pointer<Void>, Bool)>(
  symbol: 'apollo_pip_change_hat',
  assetId: apolloShared,
  isLeaf: true,
)
external int _changeHat(Pointer<Void> pip, bool isSeen);

@Native<Void Function(Pointer<Void>, Int32, Int32)>(
  symbol: 'apollo_pip_sleep_at',
  assetId: apolloShared,
  isLeaf: true,
)
external void _sleepAt(Pointer<Void> pip, int awake, int sleepy);

@Native<Void Function(Pointer<Void>, Int32)>(
  symbol: 'apollo_pip_feel',
  assetId: apolloShared,
  isLeaf: true,
)
external void _feel(Pointer<Void> pip, int mood);

@Native<Void Function(Pointer<Void>, Int32, Bool, Bool, Bool)>(
  symbol: 'apollo_pip_live',
  assetId: apolloShared,
  isLeaf: true,
)
external void _live(
  Pointer<Void> pip,
  int look,
  bool isHermesWorking,
  bool isMuted,
  bool isOnHold,
);

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_pip_settle_live',
  assetId: apolloShared,
  isLeaf: true,
)
external void _settleLive(Pointer<Void> pip);

@Native<Void Function(Pointer<Void>, Int32)>(
  symbol: 'apollo_pip_turn',
  assetId: apolloShared,
  isLeaf: true,
)
external void _turn(Pointer<Void> pip, int edge);

@Native<Bool Function(Pointer<Void>, Float, Float)>(
  symbol: 'apollo_pip_hear',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _hear(Pointer<Void> pip, double user, double voice);

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_pip_touch',
  assetId: apolloShared,
  isLeaf: true,
)
external void _touch(Pointer<Void> pip);

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_pip_cast',
  assetId: apolloShared,
  isLeaf: true,
)
external void _cast(Pointer<Void> pip);

@Native<Float Function(Pointer<Void>, Int32)>(
  symbol: 'apollo_pip_pop',
  assetId: apolloShared,
  isLeaf: true,
)
external double _pop(Pointer<Void> pip, int move);

@Native<Bool Function(Pointer<Void>)>(
  symbol: 'apollo_pip_is_leaving',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _isLeaving(Pointer<Void> pip);

@Native<Void Function(Pointer<Void>, Bool, Bool, Bool)>(
  symbol: 'apollo_pip_device',
  assetId: apolloShared,
  isLeaf: true,
)
external void _device(
  Pointer<Void> pip,
  bool isAnimated,
  bool isSaving,
  bool isStill,
);

@Native<
  Float Function(Pointer<Void>, Int64, Float, Float, Float, Float, Float, Float)
>(symbol: 'apollo_pip_draw', assetId: apolloShared, isLeaf: true)
external double _draw(
  Pointer<Void> pip,
  int now,
  double refreshRate,
  double reach,
  double diameter,
  double x,
  double y,
  double width,
);

/// Kotlin's `OrbMood` has the same ones in the same order.
enum PipMood {
  resting,
  working,
  unread,

  /// Hermes still works, while something from elsewhere waits for the user.
  workingUnread,
}

/// The edge of the screen where Pip waits, as Kotlin's `OrbEdge` has them.
enum PipEdge { left, right }

/// Kotlin's `PopMove` has the same ones in the same order.
enum PipPop { up, away }

/// What the user wants Pip to wear. He `changed` his hat by himself then.
typedef PipHatWishes = ({
  PipHat usual,
  DateTime? changed,
  PipHatRotation rotation,
  Birthday? birthday,
  bool holidays,
});

/// What decides how much Pip may move. He only holds still on a locked screen.
typedef PipDevice = ({bool isAnimated, bool savesPower, bool isLocked});

/// Pip as the shared Kotlin moves and draws him. Tells its listeners when he
/// has to be drawn again.
final class Pip() extends KotlinDrawing with ChangeNotifier {
  this : super(_create);

  /// How wide his bubble is, in logical pixels.
  static final double diameter = callKotlin(_diameter).toDouble();

  /// How far he gets from his middle at most, in any hat.
  static final double reach = callKotlin(_reach).toDouble();

  /// The names of the shaders that a [hat] needs.
  static List<String> shadersOf(PipHat hat) => hat == .none
      ? const []
      : ['hat_${hat.name}_draw', 'hat_${hat.name}_shade'];

  /// Those that he always needs.
  static const shaders = ['pip_back', 'pip_front', 'pip_whole'];

  /// How large he is now, next to his usual size.
  double get size => _size;
  double _size = 1;
  set size(double size) => _change(() => _size = size);

  /// Where his middle is, in the unit that all displays share, and how many of
  /// those make a logical pixel there. Null while something else moves him.
  ({double x, double y, double scale})? get spot => _spot;
  ({double x, double y, double scale})? _spot = (x: 0, y: 0, scale: 1);
  set spot(({double x, double y, double scale})? spot) =>
      _change(() => _spot = spot);

  /// What he wears now.
  PipHat get hat => _hatOf(callKotlin(() => _hat(handle)));

  /// Load its shaders first.
  void wear(PipHat hat) => _change(() => _wear(handle, hat.index - 1));

  /// Returns the hat that he should [wear] now.
  PipHat wish(PipHatWishes wishes, DateTime now) {
    _tell(now);
    final (:usual, :changed, :rotation, :birthday, :holidays) = wishes;
    final hat = kotlinText(usual.name);
    final leftOut = kotlinText(
      [for (final hat in rotation.leftOut) hat.name].join(','),
    );
    final born = kotlinText(birthday == null ? '' : encodeBirthday(birthday));
    return _hatOf(
      callKotlin(
        () => _wish(
          handle,
          hat.address,
          hat.length,
          changed?.millisecondsSinceEpoch ?? _nothing,
          rotation.every?.inMinutes ?? _nothing,
          leftOut.address,
          leftOut.length,
          born.address,
          born.length,
          holidays,
        ),
      ),
    );
  }

  /// Some users want another hat for every time that the assistant opens.
  void assistantOpens(DateTime now) {
    _tell(now);
    _change(() => _assistantOpens(handle));
  }

  /// Whether he should [changeHat], which needs the shaders of the [nextHat].
  /// Tell him his [wish] first. While he [isSeen], he finishes what he does.
  bool isHatDue(DateTime now, {required bool isSeen}) {
    _tell(now);
    return callKotlin(() => _isHatDue(handle, isSeen));
  }

  PipHat get nextHat => _hatOf(callKotlin(() => _nextHat(handle)));

  /// Returns the hat if he picked it himself. If he [isSeen], he may have to
  /// wake up first, and then the hat is still due.
  PipHat? changeHat({required bool isSeen}) {
    final picked = callKotlin(() => _changeHat(handle, isSeen));
    notifyListeners();
    return picked == _nothing ? null : _hatOf(picked);
  }

  void _tell(DateTime now) {
    final DateTime(:year, :month, :day) = now.toLocal();
    callKotlin(
      () => _tellTime(handle, now.millisecondsSinceEpoch, year, month, day),
    );
  }

  /// Only Dart has an entry for no hat.
  static PipHat _hatOf(int hat) => PipHat.values[hat + 1];

  void sleepAt(PipBedtime bedtime) => _change(
    () => _sleepAt(
      handle,
      bedtime.awake?.inMinutes ?? _nothing,
      bedtime.sleepy?.inMinutes ?? _nothing,
    ),
  );

  void feel(PipMood mood) => _change(() => _feel(handle, mood.index));

  /// Null outside a Live call.
  void live(BubbleLook? look) => _change(
    () => _live(
      handle,
      look?.look.index ?? _nothing,
      look?.isHermesWorking ?? false,
      look?.isMuted ?? false,
      look?.isOnHold ?? false,
    ),
  );

  /// Leaves nothing of a call behind for when he is next drawn.
  void settleLive() => callKotlin(() => _settleLive(handle));

  /// Null while he isn't at an edge.
  void turnFrom(PipEdge? edge) =>
      _change(() => _turn(handle, edge?.index ?? _nothing));

  /// How loud both sides of a Live call are, from 0 to 1.
  void hear({required double user, required double voice}) {
    if (callKotlin(() => _hear(handle, user, voice))) notifyListeners();
  }

  void touch() => _change(() => _touch(handle));

  /// Waves his wand in a call, because Skydive does something.
  void cast() => _change(() => _cast(handle));

  /// Returns how long it takes. Null stops what he does.
  Duration pop(PipPop? move) {
    final seconds = _change(() => _pop(handle, move?.index ?? _nothing));
    return Duration(microseconds: (seconds * 1e6).round());
  }

  /// He pops away, or has and stays gone until [pop] stops that.
  bool get isLeaving => callKotlin(() => _isLeaving(handle));

  void follow(PipDevice device) => _change(
    () =>
        _device(handle, device.isAnimated, device.savesPower, device.isLocked),
  );

  /// Draws him in the middle of a square that reaches as far as he does.
  /// Returns how many frames a second he wants from now on, or null.
  double? draw(Duration now, double refreshRate, double pixelRatio) {
    final rate = callKotlin(
      () => _draw(
        handle,
        now.inMilliseconds,
        refreshRate,
        reach * pixelRatio,
        diameter * size * pixelRatio,
        spot?.x ?? 0,
        spot?.y ?? 0,
        diameter * (spot?.scale ?? 0),
      ),
    );
    return rate == 0 ? null : rate;
  }

  T _change<T>(T Function() change) {
    final result = callKotlin(change);
    notifyListeners();
    return result;
  }

  @override
  void close() {
    dispose();
    super.close();
  }
}
