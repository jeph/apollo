import 'package:apollo/desktop/domain/display.dart';
import 'package:flutter_test/flutter_test.dart';

const _laptop = Display(
  id: 'laptop',
  left: 0,
  top: 0,
  width: 1500,
  height: 1000,
  scale: 2,
  free: (left: 0, top: 40, right: 1500, bottom: 920),
);
const _monitor = Display(
  id: 'monitor',
  left: 3000,
  top: -400,
  width: 2500,
  height: 1400,
  free: (left: 70, top: 0, right: 2500, bottom: 1400),
);

const DisplayPlace _onLaptop = (display: 'laptop', point: (x: 1450, y: 200));
const DisplayPlace _onMonitor = (display: 'monitor', point: (x: -100, y: 800));

void main() {
  group('DisplayLayout', () {
    const both = DisplayLayout([_laptop, _monitor]);

    test('should fall back to the main display when one is gone', () {
      expect(both.find('monitor'), _monitor);
      expect(const DisplayLayout([_laptop]).find('monitor'), _laptop);
    });

    test('should find the same spot on a display with another scale', () {
      expect(both.translate(_onLaptop, to: 'monitor'), _onMonitor);
      expect(both.translate(_onMonitor, to: 'laptop'), _onLaptop);
    });

    test('should find the display that a spot lies on', () {
      const beyond = (display: 'laptop', point: (x: 1550.0, y: 200.0));

      expect(both.locate(beyond), (
        display: 'monitor',
        point: (x: 100.0, y: 800.0),
      ));
      expect(both.locate(_onLaptop), _onLaptop);
    });

    test('should leave a spot between the displays where it is', () {
      const above = (display: 'laptop', point: (x: 700.0, y: -30.0));

      expect(both.locate(above), above);
    });
  });
}
