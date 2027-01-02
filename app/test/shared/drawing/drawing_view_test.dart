@TestOn('mac-os || windows')
library;

import 'dart:ui' as ui;

import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/drawing/drawing_view.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../native/echo.dart';

final class _Waker extends ChangeNotifier {
  void wake() => notifyListeners();
}

void main() {
  late Echo echo;
  late KotlinPlayer player;
  late _Waker waker;
  late List<Duration> drawn;
  double? rate;

  setUp(() {
    echo = Echo();
    player = KotlinPlayer(drawing: echo, shaders: DrawingShaders());
    waker = _Waker();
    drawn = [];
    rate = null;
    addTearDown(echo.close);
    addTearDown(player.dispose);
    addTearDown(waker.dispose);
  });

  Future<void> show(WidgetTester tester, {bool isShown = true}) {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.reset);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return tester.pumpWidget(
      DrawingView(
        player: player,
        draw: (now, refreshRate) {
          drawn.add(now);
          echo.draw();
          return rate;
        },
        repaint: waker,
        isShown: isShown,
      ),
    );
  }

  Future<void> pass(WidgetTester tester, {required int refreshes}) async {
    for (var i = 0; i < refreshes; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
  }

  group('Drawing view', () {
    testWidgets('should rest until it is woken', (tester) async {
      await show(tester);
      await pass(tester, refreshes: 120);
      expect(drawn, hasLength(1));
      expect(tester.binding.hasScheduledFrame, isFalse);

      waker
        ..wake()
        ..wake();
      await pass(tester, refreshes: 120);

      expect(drawn, hasLength(2));
    });

    testWidgets('should leave as many refreshes between all of its frames', (
      tester,
    ) async {
      rate = 30;
      await show(tester);
      await pass(tester, refreshes: 120);

      final gaps = {
        for (var i = 1; i < drawn.length; i++)
          (drawn[i] - drawn[i - 1]).inMicroseconds,
      };
      expect(gaps, {4 * 8333});
    });

    testWidgets('should draw in every refresh', (tester) async {
      rate = 120;
      await show(tester);
      await pass(tester, refreshes: 120);

      expect(drawn, hasLength(120));
    });

    testWidgets('should draw only while it is shown', (tester) async {
      rate = 120;
      await show(tester);
      await show(tester, isShown: false);
      final before = drawn.length;
      waker.wake();
      await pass(tester, refreshes: 120);
      expect(drawn, hasLength(before));

      await show(tester);
      await pass(tester, refreshes: 10);

      expect(drawn.length, greaterThan(before));
    });

    testWidgets('should go on in another view in the same frame', (
      tester,
    ) async {
      Future<void> showIn(int place) => tester.pumpWidget(
        Row(
          textDirection: TextDirection.ltr,
          children: [
            for (final index in [0, 1])
              Expanded(
                child: DrawingView(
                  player: player,
                  draw: (now, _) {
                    drawn.add(now);
                    echo.draw();
                    return rate;
                  },
                  repaint: waker,
                  isShown: index == place,
                ),
              ),
          ],
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      Future<List<ui.Color>> corners() async => [
        for (final boundary in tester.renderObjectList<RenderRepaintBoundary>(
          find.byType(RepaintBoundary),
        ))
          (await tester.runAsync(() async {
            final image = await boundary.toImage();
            return _colorAt((await image.toByteData())!, 5 * image.width + 15);
          }))!,
      ];
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const red = ui.Color(0xFFFF0000);
      const empty = ui.Color(0x00000000);
      await showIn(0);
      await pass(tester, refreshes: 1);
      expect(await corners(), [red, empty]);

      await showIn(1);
      expect(await corners(), [empty, red]);

      await pass(tester, refreshes: 5);
      expect(drawn, hasLength(2));
    });

    testWidgets("should draw in the display's pixels", (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await show(tester);
      await pass(tester, refreshes: 1);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary),
      );

      final pixels = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData();
        return [
          for (final x in [15, 25, 35]) _colorAt(bytes!, 5 * image.width + x),
        ];
      });

      expect(pixels, const [
        ui.Color(0xFFFF0000),
        ui.Color(0xFFFF0000),
        ui.Color(0x00000000),
      ]);
    });
  });
}

ui.Color _colorAt(ByteData rgba, int pixel) {
  final color = rgba.getUint32(4 * pixel);
  return ui.Color(color >> 8 | (color & 0xFF) << 24);
}
