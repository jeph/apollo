import 'package:apollo/pilot/domain/computer_hands.dart';

/// Carries out the steps that Pilot's rules in Kotlin have for the hands. They
/// use the names of [ComputerHands]. Places are on [_display].
final class const OrderedHands(
  final ComputerHands _hands,
  final String _display,
) {
  /// Returns the name of the [HandsFailure], or null once it is done.
  Future<String?> carryOut(Map<String, Object?> step) async {
    try {
      await _start(step);
      return null;
    } on HandsFailure catch (failure) {
      return failure.name;
    }
  }

  Future<void> _start(Map<String, Object?> step) => switch (step) {
    {'do': 'moveTo', 'x': final num x, 'y': final num y} => _hands.moveTo((
      display: _display,
      point: (x: x.toDouble(), y: y.toDouble()),
    )),
    {
      'do': 'pressButton',
      'button': final String button,
      'clickCount': final int count,
    } =>
      _hands.pressButton(MouseButton.values.byName(button), clickCount: count),
    {
      'do': 'releaseButton',
      'button': final String button,
      'clickCount': final int count,
    } =>
      _hands.releaseButton(
        MouseButton.values.byName(button),
        clickCount: count,
      ),
    {'do': 'scroll', 'right': final num right, 'down': final num down} =>
      _hands.scroll(right: right.toDouble(), down: down.toDouble()),
    {'do': 'pressKey'} => _hands.pressKey(_key(step)),
    {'do': 'releaseKey'} => _hands.releaseKey(_key(step)),
    {'do': 'useShortcut', 'shortcut': final String shortcut} =>
      _hands.useShortcut(SystemShortcut.values.byName(shortcut)),
    {'do': 'type', 'text': final String text} => _hands.type(text),
    {'do': 'releaseAll'} => _hands.releaseAll(),
    _ => throw FormatException('Unexpected step', step),
  };
}

ComputerKey _key(Map<String, Object?> step) => switch (step) {
  {'special': final String name} => SpecialKey.values.byName(name),
  {'character': final String character} => CharacterKey(character),
  _ => throw FormatException('Unexpected key', step),
};
