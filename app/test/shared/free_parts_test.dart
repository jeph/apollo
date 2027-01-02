import 'package:apollo/shared/free_parts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<List<Rect>> reports;
  const partKey = ValueKey('part');

  setUp(() => reports = []);

  Future<void> pumpApp(
    WidgetTester tester, {
    double top = 400,
    Widget above = const SizedBox.shrink(),
  }) => tester.pumpWidget(
    MaterialApp(
      builder: (context, child) =>
          FreePartsWatch(onChanged: reports.add, child: child!),
      home: Scaffold(
        body: Column(
          children: [
            SizedBox(height: 100, child: above),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: top - 100,
            ),
            const FreePart(child: SizedBox(key: partKey, height: 50)),
          ],
        ),
      ),
    ),
  );

  testWidgets('should report a part once it stands still', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(reports, [
      [tester.getRect(find.byKey(partKey))],
    ]);

    await pumpApp(tester, top: 300);
    await tester.pumpAndSettle();

    expect(reports, hasLength(2));
    expect(reports.last, [tester.getRect(find.byKey(partKey))]);
  });

  testWidgets('should report the text field while it has the focus', (
    tester,
  ) async {
    await pumpApp(tester, above: const TextField());
    await tester.pumpAndSettle();
    expect(reports.last, hasLength(1));

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(reports.last, [
      tester.getRect(find.byKey(partKey)),
      tester.getRect(find.byType(EditableText)),
    ]);

    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    expect(reports.last, hasLength(1));
  });

  testWidgets('should report the keyboard while it is open', (tester) async {
    await pumpApp(tester, top: 300);
    addTearDown(tester.view.reset);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 200 * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();

    expect(reports.last.last, const Rect.fromLTWH(0, 400, 800, 200));
  });

  testWidgets('should leave out what is under another page, but not under a '
      'dialog', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    navigator.push(
      DialogRoute<void>(
        context: navigator.context,
        builder: (_) => const SizedBox.shrink(),
      ),
    );
    await tester.pumpAndSettle();
    expect(reports, hasLength(1));
    navigator.pop();
    await tester.pumpAndSettle();

    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(reports.last, isEmpty);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(reports.last, hasLength(1));
  });

  testWidgets('should let the app rest once nothing moves', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();

    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
