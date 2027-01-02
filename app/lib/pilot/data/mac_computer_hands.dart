import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/pilot/domain/computer_hands.dart';
import 'package:flutter/services.dart';

final class const MacComputerHands(final MethodChannel _channel)
    implements ComputerHands {
  @override
  Future<bool> get areAllowed async =>
      await _channel.invokeMethod<bool>('areAllowed') ?? false;

  @override
  Future<void> askForPermission() => _call('askForPermission');

  @override
  Future<void> moveTo(DisplayPlace place) => _call('moveTo', {
    'display': place.display,
    'x': place.point.x,
    'y': place.point.y,
  });

  @override
  Future<void> pressButton(MouseButton button, {int clickCount = 1}) =>
      _call('pressButton', {'button': button.name, 'clickCount': clickCount});

  @override
  Future<void> releaseButton(MouseButton button, {int clickCount = 1}) =>
      _call('releaseButton', {'button': button.name, 'clickCount': clickCount});

  @override
  Future<void> scroll({double right = 0, double down = 0}) =>
      _call('scroll', {'right': right, 'down': down});

  @override
  Future<void> pressKey(ComputerKey key) => _call('pressKey', _encode(key));

  @override
  Future<void> releaseKey(ComputerKey key) => _call('releaseKey', _encode(key));

  @override
  Future<void> useShortcut(SystemShortcut shortcut) =>
      _call('useShortcut', {'shortcut': shortcut.name});

  @override
  Future<void> type(String text) => _call('type', {'text': text});

  @override
  Future<void> releaseAll() => _call('releaseAll');

  Map<String, Object> _encode(ComputerKey key) => switch (key) {
    CharacterKey(:final character) => {'character': character},
    SpecialKey(:final name) => {'special': name},
  };

  Future<void> _call(String command, [Map<String, Object>? arguments]) async {
    try {
      await _channel.invokeMethod<void>(command, arguments);
    } on PlatformException catch (error) {
      throw HandsFailure.values.asNameMap()[error.code] ?? HandsFailure.failed;
    }
  }
}
