import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/domain/assistant_switch.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/presentation/desktop_assistant_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('DesktopAssistantSection', () {
    late _Switch stored;
    late ValueNotifier<bool> isShortcutRefused;

    setUp(() {
      stored = _Switch();
      isShortcutRefused = ValueNotifier(false);
      addTearDown(isShortcutRefused.dispose);
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: Scaffold(
            body: DesktopAssistantSection(
              ports: (
                assistant: await AssistantSwitchController.load(stored),
                isShortcutRefused: isShortcutRefused,
              ),
              system: macSystem,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<bool> switches(WidgetTester tester) => [
      for (final it in tester.widgetList<ApolloSwitch>(
        find.byType(ApolloSwitch),
      ))
        it.value,
    ];

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    testWidgets('should be off at first and turn on', (tester) async {
      await pump(tester);
      expect(switches(tester), [false]);

      await tap(tester, 'Assistant');

      expect(switches(tester), [true]);
      expect(stored.on, isTrue);
    });

    testWidgets('should keep what was set when saving fails', (tester) async {
      await pump(tester);
      stored.fails = true;

      await tap(tester, 'Assistant');

      expect(switches(tester), [false]);
      expect(
        find.text('Couldn’t save this setting. Try again.'),
        findsOneWidget,
      );
    });

    testWidgets('should tell when the shortcut is taken', (tester) async {
      await pump(tester);

      isShortcutRefused.value = true;
      await tester.pump();

      expect(
        find.text('macOS or another app already uses this shortcut.'),
        findsOneWidget,
      );
    });
  });
}

final class _Switch() implements AssistantSwitchRepository {
  bool on = false;
  bool fails = false;

  @override
  Future<bool> isOn() async => on;

  @override
  Future<void> setOn({required bool on}) async {
    if (fails) throw const FormatException();
    this.on = on;
  }
}
