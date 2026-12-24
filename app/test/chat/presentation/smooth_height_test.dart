import 'package:apollo/chat/presentation/smooth_height.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('A smooth height', () {
    const frame = Duration(milliseconds: 16);

    Future<double> show(
      WidgetTester tester,
      double height, {
      double available = 600,
      Object? subject,
    }) async {
      await tester.pumpWidget(
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: available),
            child: SmoothHeight(
              alignment: Alignment.topCenter,
              subject: subject,
              child: SizedBox(width: 100, height: height),
            ),
          ),
        ),
        duration: frame,
      );
      return tester.getSize(find.byType(SmoothHeight)).height;
    }

    testWidgets('should keep up with a child that grows on every frame', (
      tester,
    ) async {
      var shown = await show(tester, 100);
      for (var height = 105.0; height <= 400; height += 5) {
        final next = await show(tester, height);
        expect(next, greaterThanOrEqualTo(shown));
        expect(next, greaterThan(height - 50));
        shown = next;
      }
      await tester.pumpAndSettle();
      expect(await show(tester, 400), 400);
    });

    testWidgets('should change quickly but not at once to the height of '
        'something else', (tester) async {
      await show(tester, 100, subject: 'trip');
      expect(await show(tester, 400, subject: 'lunch'), 100);

      final heights = [
        for (var i = 0; i < 10; i++) await show(tester, 400, subject: 'lunch'),
      ];

      expect(heights.first, inExclusiveRange(150, 300));
      expect(heights.last, inInclusiveRange(395, 400));
      expect(heights, [...heights]..sort());
    });

    testWidgets('should follow the space it gets while it is full', (
      tester,
    ) async {
      await show(tester, 900);
      for (var available = 600.0; available >= 300; available -= 20) {
        expect(await show(tester, 900, available: available), available);
      }
      for (var available = 300.0; available <= 600; available += 20) {
        expect(await show(tester, 900, available: available), available);
      }
    });
  });
}
