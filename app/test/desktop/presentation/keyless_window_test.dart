import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/desktop/presentation/keyless_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';

void main() {
  late int presses;

  Widget build() => KeylessWindow(
    appearance: AppearanceController(repository: MemoryAppearanceRepository()),
    child: TextButton(onPressed: () => presses++, child: const Text('Allow')),
  );

  setUp(() => presses = 0);

  testWidgets('should press nothing with the keyboard', (tester) async {
    await tester.pumpWidget(build());

    for (final key in [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    expect(presses, 0);

    await tester.tap(find.text('Allow'));
    expect(presses, 1);
  });

  testWidgets('should leave the keyboard to who has it', (tester) async {
    final composer = FocusNode();
    addTearDown(composer.dispose);
    Widget screen(Widget floating) => Column(
      textDirection: TextDirection.ltr,
      children: [
        Focus(focusNode: composer, child: const SizedBox.square(dimension: 9)),
        Expanded(child: floating),
      ],
    );
    await tester.pumpWidget(screen(const SizedBox()));
    composer.requestFocus();
    await tester.pump();

    await tester.pumpWidget(screen(build()));
    await tester.pumpAndSettle();

    expect(composer.hasPrimaryFocus, isTrue);
  });

  testWidgets('should still let a screen reader press', (tester) async {
    await tester.pumpWidget(build());

    tester.semantics.tap(find.semantics.byLabel('Allow'));

    expect(presses, 1);
  });
}
