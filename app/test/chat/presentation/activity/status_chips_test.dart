import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/presentation/activity/status_chips.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Status chips', () {
    Future<void> show(WidgetTester tester, List<String> statuses) =>
        tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: StatusChips(statuses),
              ),
            ),
          ),
        );

    for (final (status, emoji, text) in [
      ('💭 Recalled 3 memories', '💭\uFE0F', 'Recalled 3 memories'),
      ('⚠️ Model fallback', '⚠️', 'Model fallback'),
      ('⚠ Compression failed', '⚠️', 'Compression failed'),
      ('👩‍💻  東京 is ready', '👩‍💻', '東京 is ready'),
    ]) {
      testWidgets('should show the emoji of "$status" as its icon', (
        tester,
      ) async {
        await show(tester, [status]);

        expect(find.text(emoji), findsOneWidget);
        expect(find.text(text), findsOneWidget);
        expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
      });
    }

    for (final status in [
      'Session is free; loading the latest transcript...',
      '↻ Stream interrupted',
      '3 providers left',
      '⏳',
    ]) {
      testWidgets('should show "$status" whole with an info icon', (
        tester,
      ) async {
        await show(tester, [status]);

        expect(find.text(status), findsOneWidget);
        expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
      });
    }

    testWidgets('should be as wide as each other, whatever their text', (
      tester,
    ) async {
      await show(tester, ['💭 Short', '⚠️ ${'Very long status ' * 30}']);

      final widths = [
        for (final chip in tester.widgetList(find.byType(DecoratedBox)))
          tester.getSize(find.byWidget(chip)).width,
      ];
      expect(widths.toSet(), {800});
      expect(tester.takeException(), isNull);
    });
  });
}
