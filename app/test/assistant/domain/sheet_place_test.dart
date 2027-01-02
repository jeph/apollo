import 'package:apollo/assistant/domain/sheet_place.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:flutter_test/flutter_test.dart';

Display _display(double width, double height, DisplayArea free) => Display(
  id: 'laptop',
  left: 0,
  top: 0,
  width: width,
  height: height,
  free: free,
);

void main() {
  group('placeSheet', () {
    test('should rest above the Dock and reach behind it', () {
      final place = placeSheet(
        _display(1500, 1000, (left: 0, top: 40, right: 1500, bottom: 920)),
      );

      expect(place.width, 720);
      expect(place.height, 960);
      expect(place.center, (display: 'laptop', point: (x: 750, y: 520)));
      expect(place.insets, (side: 32, top: 32, bottom: 80));
    });

    test('should be in the middle of what a Dock at the side leaves', () {
      final place = placeSheet(
        _display(1500, 1000, (left: 100, top: 40, right: 1500, bottom: 1000)),
      );

      expect(place.center.point.x, 800);
      expect(place.insets.bottom, 0);
    });

    test('should stay at the bottom of a tall display', () {
      final place = placeSheet(
        _display(1440, 2560, (left: 0, top: 30, right: 1440, bottom: 2480)),
      );

      expect(place.height, 1028);
      expect(place.center.point.y + place.height / 2, 2560);
    });

    test('should be no wider than a narrow display', () {
      final place = placeSheet(
        _display(500, 900, (left: 0, top: 30, right: 500, bottom: 900)),
      );

      expect(place.width, 500);
    });
  });
}
