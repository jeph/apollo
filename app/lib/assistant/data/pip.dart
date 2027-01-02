import 'dart:convert';
import 'dart:ffi';

import 'package:apollo/assistant/domain/pip_hat.dart';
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

@Native<Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_pip_recall',
  assetId: apolloShared,
  isLeaf: true,
)
external int _recall(Pointer<Void> pip, Pointer<Uint16> stored, int length);

@Native<Bool Function(Pointer<Void>, Bool, Bool)>(
  symbol: 'apollo_pip_belongs',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _belongs(Pointer<Void> pip, bool isLive, bool keepsChat);

@Native<Bool Function(Pointer<Void>, Bool, Bool, Bool)>(
  symbol: 'apollo_pip_holds_chat',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _holdsChat(
  Pointer<Void> pip,
  bool isLive,
  bool keepsChat,
  bool isWorking,
);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_pip_chat',
  assetId: apolloShared,
  isLeaf: true,
)
external int _chat(Pointer<Void> pip, Pointer<Uint16> into, int room);

@Native<Bool Function(Pointer<Void>, Bool)>(
  symbol: 'apollo_pip_dismiss',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _dismiss(Pointer<Void> pip, bool isDismissed);

@Native<Bool Function(Pointer<Void>, Bool)>(
  symbol: 'apollo_pip_pin',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _pin(Pointer<Void> pip, bool isPinned);

@Native<Bool Function(Pointer<Void>, Bool, Bool)>(
  symbol: 'apollo_pip_work',
  assetId: apolloShared,
  isLeaf: true,
)
external bool _work(Pointer<Void> pip, bool isWorking, bool isInSheet);

@Native<
  Int32 Function(
    Pointer<Void>,
    Pointer<Uint16>,
    Int32,
    Pointer<Uint16>,
    Int32,
    Bool,
    Pointer<Uint16>,
    Int32,
  )
>(symbol: 'apollo_pip_describe', assetId: apolloShared, isLeaf: true)
external int _describe(
  Pointer<Void> pip,
  Pointer<Uint16> agentName,
  int nameLength,
  Pointer<Uint16> title,
  int titleLength,
  bool isWorking,
  Pointer<Uint16> into,
  int room,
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

/// The edge of the screen where Pip waits, as Kotlin's `OrbEdge` has them.
enum PipEdge { left, right }

/// Kotlin's `PopMove` has the same ones in the same order.
enum PipPop { up, away }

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

  /// Takes all that Apollo has [stored]. Returns the hat that he should [wear]
  /// now.
  PipHat recall(Map<String, Object?> stored, DateTime now) {
    _tell(now);
    final text = kotlinText(jsonEncode(stored));
    return _hatOf(_change(() => _recall(handle, text.address, text.length)));
  }

  /// Whether he waits at the edge of the screen.
  bool belongs({required bool isLive, required bool keepsChat}) =>
      callKotlin(() => _belongs(handle, isLive, keepsChat));

  /// Whether a chat or a Live call still needs Apollo, also after he was
  /// dismissed.
  bool holdsChat({
    required bool isLive,
    required bool keepsChat,
    required bool isWorking,
  }) => callKotlin(() => _holdsChat(handle, isLive, keepsChat, isWorking));

  /// What a click on him opens, or null for what the sheet showed last.
  String? get chat {
    final chat = readKotlinText(
      (into) => _chat(handle, into.address, into.length),
    );
    return chat.isEmpty ? null : chat;
  }

  /// Shows whether Hermes works, and what waits for the user elsewhere, unless
  /// he [isInSheet].
  void work({required bool isWorking, bool isInSheet = false}) {
    if (callKotlin(() => _work(handle, isWorking, isInSheet))) {
      notifyListeners();
    }
  }

  /// Whether the user dropped him on the X, and hasn't used the assistant
  /// since. Returns whether that is new and has to be stored.
  bool dismiss({required bool isDismissed}) =>
      callKotlin(() => _dismiss(handle, isDismissed));

  /// Whether he stays until the shortcut opens the assistant, which he only
  /// does once Apollo is paired. Returns whether that is new and has to be
  /// stored.
  bool pin({required bool isPinned}) =>
      callKotlin(() => _pin(handle, isPinned));

  /// What a screen reader says of him outside a call. The [title] is that of
  /// the chat in the assistant.
  String describe(String agentName, String? title, {required bool isWorking}) {
    final name = kotlinText(agentName);
    final chat = kotlinText(title ?? '');
    return readKotlinText(
      (into) => _describe(
        handle,
        name.address,
        name.length,
        chat.address,
        chat.length,
        isWorking,
        into.address,
        into.length,
      ),
    );
  }

  /// Some users want another hat for every time that the assistant opens.
  void assistantOpens(DateTime now) {
    _tell(now);
    _change(() => _assistantOpens(handle));
  }

  /// Whether he should [changeHat], which needs the shaders of the [nextHat].
  /// [recall] first. While he [isSeen], he finishes what he does.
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
