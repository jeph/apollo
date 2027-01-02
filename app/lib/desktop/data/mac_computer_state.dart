import 'dart:async';

import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:flutter/services.dart';

final class MacComputerState(final MethodChannel _channel)
    implements ComputerStateSource {
  this {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _changes.add(_decode(call.arguments));
    });
  }

  final _changes = StreamController<ComputerState>.broadcast(sync: true);

  @override
  Stream<ComputerState> get changes => _changes.stream;

  @override
  Future<ComputerState> state() async =>
      _decode(await _channel.invokeMethod<Object?>('state'));
}

ComputerState _decode(Object? value) => switch (value) {
  {
    'savesPower': final bool savesPower,
    'reducesMotion': final bool reducesMotion,
    'isLocked': final bool isLocked,
    'isScreenOff': final bool isScreenOff,
  } =>
    (
      savesPower: savesPower,
      reducesMotion: reducesMotion,
      isLocked: isLocked,
      isScreenOff: isScreenOff,
    ),
  _ => throw FormatException('Unexpected state of the computer', value),
};
