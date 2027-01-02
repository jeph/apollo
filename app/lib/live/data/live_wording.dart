import 'dart:ffi';

import 'package:apollo/shared/native/apollo_shared.dart';

@Native<Int32 Function(Pointer<Uint16>, Int32)>(
  symbol: 'apollo_live_on',
  assetId: apolloShared,
  isLeaf: true,
)
external int _liveOn(Pointer<Uint16> into, int room);

/// What Apollo says outside its windows for as long as a Live call lasts.
final String liveIsOn = readKotlinText(
  (into) => _liveOn(into.address, into.length),
);
