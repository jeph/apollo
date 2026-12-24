import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

void usePhoneSize() {
  final view =
      TestWidgetsFlutterBinding.ensureInitialized()
          .platformDispatcher
          .views
          .single
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
  addTearDown(view.reset);
}

/// Counts the frames that the app asks for on a 120 Hz display.
Future<int> countFrames(WidgetTester tester, Duration duration) async {
  const refresh = Duration(microseconds: Duration.microsecondsPerSecond ~/ 120);
  var frames = 0;
  for (var passed = Duration.zero; passed < duration; passed += refresh) {
    await tester.binding.delayed(refresh);
    if (!tester.binding.hasScheduledFrame) continue;
    frames++;
    await tester.pump();
  }
  return frames;
}

Future<void> settleLiveStreams(
  WidgetTester tester, {
  bool settleAnimations = true,
}) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  if (settleAnimations) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 300));
  }
}
