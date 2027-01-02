import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:apollo/shared/native/apollo_shared.dart';

@Native<Pointer<Void> Function(Int32, Int32, Int32, Int32)>(
  symbol: 'apollo_pilot_create',
  assetId: apolloShared,
  isLeaf: true,
)
external Pointer<Void> _create(
  int pictureWidth,
  int pictureHeight,
  int width,
  int height,
);

@Native<Int32 Function(Pointer<Float>, Int32)>(
  symbol: 'apollo_pilot_send_times',
  assetId: apolloShared,
  isLeaf: true,
)
external int _sendTimes(Pointer<Float> into, int room);

/// When pictures go to Skydive, in milliseconds. One never comes sooner after
/// another than the shortest gap, and is repeated if nothing changes. An app
/// needs a moment to react to what was done to it.
typedef SendTimes = ({int shortestGap, int repeatAfter, int reaction});

/// The same as on Android.
SendTimes readSendTimes() {
  final times = Float32List(3);
  callKotlin(() => _sendTimes(times.address, times.length));
  final [shortestGap, repeatAfter, reaction] = times;
  return (
    shortestGap: shortestGap.toInt(),
    repeatAfter: repeatAfter.toInt(),
    reaction: reaction.toInt(),
  );
}

@Native<Int64 Function(Pointer<Void>, Pointer<Uint16>, Int32, Int64)>(
  symbol: 'apollo_pilot_advance',
  assetId: apolloShared,
  isLeaf: true,
)
external int _advance(
  Pointer<Void> pilot,
  Pointer<Uint16> event,
  int length,
  int now,
);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_pilot_step',
  assetId: apolloShared,
  isLeaf: true,
)
external int _step(Pointer<Void> pilot, Pointer<Uint16> into, int room);

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_pilot_step_taken',
  assetId: apolloShared,
  isLeaf: true,
)
external void _stepTaken(Pointer<Void> pilot);

@Native<Void Function(Pointer<Void>, Float)>(
  symbol: 'apollo_pilot_draw_ink',
  assetId: apolloShared,
  isLeaf: true,
)
external void _drawInk(Pointer<Void> pilot, double pixelRatio);

/// The size of Skydive's pictures, and of the display in logical pixels.
typedef PilotSizes = ({
  int pictureWidth,
  int pictureHeight,
  int width,
  int height,
});

/// Pilot's rules, which are in Kotlin and the same on every system. They take
/// events, and say what to do in steps. They draw Skydive's ink.
final class PilotRules extends KotlinDrawing {
  new(PilotSizes sizes)
    : super(
        () => _create(
          sizes.pictureWidth,
          sizes.pictureHeight,
          sizes.width,
          sizes.height,
        ),
      );

  static final _nothing = Uint16List(0);

  /// Does all that is due by [now], and takes the [event] if there is one.
  /// Returns when to call it again, or null to wait for the next event. The
  /// clock may start anywhere.
  Duration? advance(Duration now, {Map<String, Object?>? event}) {
    final text = event == null ? _nothing : kotlinText(jsonEncode(event));
    final due = callKotlin(
      () => _advance(handle, text.address, text.length, now.inMilliseconds),
    );
    return due < 0 ? null : Duration(milliseconds: due);
  }

  /// What to do next. A step that has a number, in `step`, has to be answered.
  Map<String, Object?>? takeStep() {
    final text = readKotlinText(
      (into) => _step(handle, into.address, into.length),
    );
    if (text.isEmpty) return null;
    callKotlin(() => _stepTaken(handle));
    return jsonDecode(text) as Map<String, Object?>;
  }

  /// In the display's own pixels. A logical one has [pixelRatio] of them.
  void drawInk(double pixelRatio) =>
      callKotlin(() => _drawInk(handle, pixelRatio));
}
