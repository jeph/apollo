import 'dart:ui';

import 'package:apollo/desktop/presentation/window_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('WindowView', () {
    testWidgets('should not draw a window while another one changes', (
      tester,
    ) async {
      final windows = await _open(tester, content: const Text('Still'));

      windows.pip.value++;
      await tester.pump();

      expect(
        (sheet: windows.sheet.pictures, pip: windows.pipView.pictures),
        (sheet: 1, pip: 2),
      );
    });

    testWidgets('should draw a window when something deep in it changes', (
      tester,
    ) async {
      final words = ValueNotifier('Think');
      final windows = await _open(
        tester,
        content: RepaintBoundary(
          child: Opacity(
            opacity: 0.5,
            child: RepaintBoundary(
              child: ValueListenableBuilder(
                valueListenable: words,
                builder: (_, words, _) => Text(words),
              ),
            ),
          ),
        ),
      );

      words.value = 'Thinking';
      await tester.pump();

      expect(windows.sheet.pictures, 2);
    });

    testWidgets('should draw a blinking cursor', (tester) async {
      final windows = await _open(
        tester,
        content: const Material(child: TextField(autofocus: true)),
      );
      await tester.pump();
      final before = windows.sheet.pictures;

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(windows.sheet.pictures, before + 2);
    });

    testWidgets('should draw a video in every frame', (tester) async {
      final windows = await _open(
        tester,
        content: const RepaintBoundary(child: Texture(textureId: 1)),
      );

      windows.pip.value++;
      await tester.pump();

      expect(windows.sheet.pictures, 2);
    });

    testWidgets('should stop drawing once the video is gone', (tester) async {
      final showsVideo = ValueNotifier(true);
      final windows = await _open(
        tester,
        content: ValueListenableBuilder(
          valueListenable: showsVideo,
          builder: (_, shows, _) =>
              shows ? const Texture(textureId: 1) : const SizedBox(),
        ),
      );
      showsVideo.value = false;
      await tester.pump();
      final before = windows.sheet.pictures;

      windows.pip.value++;
      await tester.pump();

      expect(windows.sheet.pictures, before);
    });

    testWidgets('should draw again when the system reports a display', (
      tester,
    ) async {
      final windows = await _open(tester, content: const Text('Still'));

      tester.platformDispatcher.onMetricsChanged!();
      await tester.pump();

      expect(windows.sheet.pictures, 2);
    });

    testWidgets('should draw the only window in every frame', (tester) async {
      final window = _CountingView(tester.view, viewId: 7);
      await tester.pumpWidget(
        WindowView(view: window, child: const SizedBox()),
        wrapWithView: false,
      );

      tester.binding.scheduleFrame();
      await tester.pump();

      expect(window.pictures, 2);
    });
  });
}

Future<({_CountingView sheet, _CountingView pipView, ValueNotifier<int> pip})>
_open(WidgetTester tester, {required Widget content}) async {
  final sheet = _CountingView(tester.view, viewId: 7);
  final pipView = _CountingView(tester.view, viewId: 8);
  final pip = ValueNotifier(0);
  await tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: ViewCollection(
        views: [
          WindowView(
            view: sheet,
            child: MaterialApp(home: content),
          ),
          WindowView(
            view: pipView,
            child: ValueListenableBuilder(
              valueListenable: pip,
              builder: (_, move, _) => Text('$move'),
            ),
          ),
        ],
      ),
    ),
    wrapWithView: false,
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 1));
  sheet.pictures = pipView.pictures = 1;
  return (sheet: sheet, pipView: pipView, pip: pip);
}

final class _CountingView(
  FlutterView view, {
  @override required final int viewId,
}) extends TestFlutterView {
  this
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher as TestPlatformDispatcher,
        display: view.display as TestDisplay,
      );

  int pictures = 0;

  @override
  void render(Scene scene, {Size? size}) => pictures++;
}
