import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pictureFor', () {
    for (final (what, display, picture) in const [
      ('a small display', (width: 1920, height: 1080), (1920, 1080)),
      ('odd edges', (width: 1367, height: 769), (1366, 768)),
      ('exactly the limit', (width: 2720, height: 1536), (2720, 1536)),
    ]) {
      test('should keep the size of $what', () {
        final size = pictureFor(display);

        expect((size.width, size.height), picture);
      });
    }

    for (final display in const [
      (width: 3024, height: 1964),
      (width: 3840, height: 2160),
      (width: 2160, height: 3840),
      (width: 5120, height: 1440),
      (width: 6016, height: 3384),
    ]) {
      test('should shrink $display as little as needed', () {
        final (:width, :height) = pictureFor(display);
        final blocks = (width / 16).ceil() * (height / 16).ceil();

        expect(blocks, inInclusiveRange(16384 * 0.98, 16384));
        expect((width.isEven, height.isEven), (true, true));
        expect(width / height, closeTo(display.width / display.height, 0.005));
      });
    }
  });
}
