import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('A shortcut for every app', () {
    const k = 0x7000e;
    const space = 0x7002c;
    const f5 = 0x7003e;

    for (final (label, keys, isFree) in [
      ('K', const KeyCombination(key: k, name: 'K'), false),
      ('shift K', const KeyCombination(key: k, name: 'K', shift: true), false),
      ('alt K', const KeyCombination(key: k, name: 'K', alt: true), false),
      ('meta K', const KeyCombination(key: k, name: 'K', meta: true), false),
      (
        'alt meta K',
        const KeyCombination(key: k, name: 'K', alt: true, meta: true),
        true,
      ),
      (
        'shift alt K',
        const KeyCombination(key: k, name: 'K', shift: true, alt: true),
        true,
      ),
      ('Space', const KeyCombination(key: space, name: 'Space'), false),
      (
        'shift Space',
        const KeyCombination(key: space, name: 'Space', shift: true),
        false,
      ),
      (
        'alt Space',
        const KeyCombination(key: space, name: 'Space', alt: true),
        true,
      ),
      ('F5', const KeyCombination(key: f5, name: 'F5'), true),
    ]) {
      test('should ${isFree ? '' : 'not '}be $label', () {
        expect(keys.isFreeInApps, isFree);
      });
    }
  });
}
