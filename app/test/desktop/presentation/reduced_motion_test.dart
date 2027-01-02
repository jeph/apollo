import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:apollo/desktop/presentation/reduced_motion.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';

ComputerState _computer({required bool reducesMotion}) => (
  savesPower: false,
  reducesMotion: reducesMotion,
  isLocked: false,
  isScreenOff: false,
);

void main() {
  group('ReducedMotion', () {
    late FakeComputer computer;
    late bool isStill;

    setUp(() => computer = FakeComputer());

    Future<void> show(WidgetTester tester) async {
      await tester.pumpWidget(
        ReducedMotion(
          computer: computer,
          child: ViewAnchor(
            view: View(
              view: OtherWindowView(tester.view, 7),
              child: Builder(
                builder: (context) {
                  isStill = MediaQuery.disableAnimationsOf(context);
                  return const SizedBox();
                },
              ),
            ),
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('should keep other windows still from the start', (
      tester,
    ) async {
      computer.current = _computer(reducesMotion: true);
      await show(tester);

      expect(isStill, isTrue);
    });

    testWidgets('should follow the setting', (tester) async {
      await show(tester);
      expect(isStill, isFalse);

      computer.change(_computer(reducesMotion: true));
      await tester.pump();
      expect(isStill, isTrue);

      computer.change(_computer(reducesMotion: false));
      await tester.pump();
      expect(isStill, isFalse);
    });
  });
}
