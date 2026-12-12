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
