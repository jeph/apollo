import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/presentation/message_window.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/appearance_fakes.dart';

void main() {
  testWidgets('A long message should fit its window', (tester) async {
    const text =
        'Pilot hung up after 30 quiet minutes, and this goes on for longer '
        'than anything that Apollo says today';
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 480,
          height: 96,
          child: MessageWindow(
            text: ValueNotifier(text),
            appearance: AppearanceController(
              repository: MemoryAppearanceRepository(),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text(text)).width, lessThan(480));
  });
}
