import 'dart:ffi';
import 'dart:typed_data';

import 'package:apollo/shared/native/apollo_shared.dart';

@Native<Pointer<Void> Function(Pointer<Uint16>, Int32)>(
  symbol: 'apollo_echo_create',
  assetId: apolloShared,
  isLeaf: true,
)
external Pointer<Void> _create(Pointer<Uint16> text, int length);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_echo_text',
  assetId: apolloShared,
  isLeaf: true,
)
external int _text(Pointer<Void> echo, Pointer<Uint16> into, int room);

@Native<Int32 Function(Pointer<Void>, Float, Pointer<Float>, Int32)>(
  symbol: 'apollo_echo_numbers',
  assetId: apolloShared,
  isLeaf: true,
)
external int _numbers(
  Pointer<Void> echo,
  double value,
  Pointer<Float> into,
  int room,
);

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_echo_draw',
  assetId: apolloShared,
  isLeaf: true,
)
external void _draw(Pointer<Void> echo);

@Native<Void Function(Pointer<Void>, Float)>(
  symbol: 'apollo_echo_write',
  assetId: apolloShared,
  isLeaf: true,
)
external void _write(Pointer<Void> echo, double room);

final class Echo extends KotlinDrawing {
  new([String text = 'Pip']) : this._(kotlinText(text));

  new _(Uint16List text) : super(() => _create(text.address, text.length));

  String get text =>
      readKotlinText((into) => _text(handle, into.address, into.length));

  int numbers(double value, Float32List into) =>
      callKotlin(() => _numbers(handle, value, into.address, into.length));

  void draw() => callKotlin(() => _draw(handle));

  void write({required double room}) => callKotlin(() => _write(handle, room));
}
