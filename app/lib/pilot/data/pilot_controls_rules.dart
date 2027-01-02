import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/shared/native/apollo_shared.dart';

@Native<Int32 Function(Pointer<Uint16>, Int32)>(
  symbol: 'apollo_pilot_wording',
  assetId: apolloShared,
  isLeaf: true,
)
external int _wording(Pointer<Uint16> into, int room);

@Native<Int32 Function(Pointer<Int32>, Pointer<Int32>, Pointer<Float>, Int32)>(
  symbol: 'apollo_bar_spot',
  assetId: apolloShared,
  isLeaf: true,
)
external int _barSpot(
  Pointer<Int32> bar,
  Pointer<Int32> area,
  Pointer<Float> into,
  int room,
);

@Native<
  Int32 Function(
    Float,
    Float,
    Pointer<Int32>,
    Pointer<Int32>,
    Pointer<Float>,
    Int32,
  )
>(symbol: 'apollo_bar_place', assetId: apolloShared, isLeaf: true)
external int _barPlace(
  double across,
  double down,
  Pointer<Int32> bar,
  Pointer<Int32> area,
  Pointer<Float> into,
  int room,
);

@Native<Int32 Function(Pointer<Int32>, Pointer<Int32>, Pointer<Float>, Int32)>(
  symbol: 'apollo_room_beside_bar',
  assetId: apolloShared,
  isLeaf: true,
)
external int _roomBesideBar(
  Pointer<Int32> bar,
  Pointer<Int32> area,
  Pointer<Float> into,
  int room,
);

typedef PilotWording = ({
  String isOn,
  String stop,
  String decline,
  String agree,
});

final PilotWording pilotWording = switch (jsonDecode(
  readKotlinText((into) => _wording(into.address, into.length)),
)) {
  {
    'isOn': final String isOn,
    'stop': final String stop,
    'decline': final String decline,
    'agree': final String agree,
  } =>
    (isOn: isOn, stop: stop, decline: decline, agree: agree),
  final other => throw FormatException('Unknown wording: $other'),
};

/// Where a bar is, as shares of the room around it. So it stays in place when
/// the display changes.
typedef BarSpot = ({double across, double down});

const BarSpot topMiddle = (across: 0.5, down: 0);

/// The nearest spot inside the [area].
BarSpot spotOf(DisplayArea bar, DisplayArea area) {
  final (barBox, areaBox) = (_box(bar), _box(area));
  final [across, down] = _read(
    (into) =>
        _barSpot(barBox.address, areaBox.address, into.address, into.length),
  );
  return (across: across, down: down);
}

DisplayArea placeBar(
  BarSpot spot, {
  required double width,
  required double height,
  required DisplayArea area,
}) {
  final bar = _box((left: 0, top: 0, right: width, bottom: height));
  final areaBox = _box(area);
  final [left, top] = _read(
    (into) => _barPlace(
      spot.across,
      spot.down,
      bar.address,
      areaBox.address,
      into.address,
      into.length,
    ),
  );
  return (left: left, top: top, right: left + width, bottom: top + height);
}

/// What is left of the [area] above or below the [bar].
DisplayArea roomBeside(DisplayArea bar, DisplayArea area) {
  final (barBox, areaBox) = (_box(bar), _box(area));
  final [top, bottom] = _read(
    (into) => _roomBesideBar(
      barBox.address,
      areaBox.address,
      into.address,
      into.length,
    ),
  );
  return (left: area.left, top: top, right: area.right, bottom: bottom);
}

Int32List _box(DisplayArea area) => Int32List.fromList([
  area.left.round(),
  area.top.round(),
  area.right.round(),
  area.bottom.round(),
]);

Float32List _read(int Function(Float32List into) write) {
  final into = Float32List(2);
  callKotlin(() => write(into));
  return into;
}
