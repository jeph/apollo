import 'dart:async';

import 'package:apollo/desktop/domain/display.dart';
import 'package:flutter/services.dart';

final class MacDisplays(final MethodChannel _channel) implements Displays {
  this {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _changes.add(_decodeLayout(call.arguments));
    });
  }

  final _changes = StreamController<DisplayLayout>.broadcast(sync: true);

  @override
  Stream<DisplayLayout> get changes => _changes.stream;

  @override
  Future<DisplayLayout> layout() async =>
      _decodeLayout(await _channel.invokeMethod<Object?>('layout'));

  @override
  Future<DisplayPlace> pointer() async =>
      switch (await _channel.invokeMethod<Object?>('pointer')) {
        {
          'display': final String display,
          'x': final double x,
          'y': final double y,
        } =>
          (display: display, point: (x: x, y: y)),
        final other => throw FormatException('Unexpected pointer', other),
      };
}

DisplayLayout _decodeLayout(Object? value) => DisplayLayout([
  for (final display in value! as List<Object?>) _decodeDisplay(display),
]);

Display _decodeDisplay(Object? value) => switch (value) {
  {
    'id': final String id,
    'left': final double left,
    'top': final double top,
    'width': final double width,
    'height': final double height,
    'freeLeft': final double freeLeft,
    'freeTop': final double freeTop,
    'freeRight': final double freeRight,
    'freeBottom': final double freeBottom,
  } =>
    Display(
      id: id,
      left: left,
      top: top,
      width: width,
      height: height,
      free: (
        left: freeLeft,
        top: freeTop,
        right: freeRight,
        bottom: freeBottom,
      ),
    ),
  _ => throw FormatException('Unexpected display', value),
};
