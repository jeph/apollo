import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/domain/assistant_switch.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/login_item.dart';
import 'package:apollo/desktop/presentation/desktop_assistant_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('DesktopAssistantSection', () {
    late _Switch stored;
    late _LoginItem loginItem;
    late ValueNotifier<bool> isShortcutRefused;

    setUp(() {
      stored = _Switch();
      loginItem = _LoginItem();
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
                loginItem: loginItem,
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

    testWidgets('should be off at first and turn both on', (tester) async {
      await pump(tester);
      expect(switches(tester), [false, false]);
      expect(find.text('Starts without a window'), findsNothing);

      await tap(tester, 'Assistant');
      await tap(tester, 'Open at login');

      expect(find.text('Starts without a window'), findsOneWidget);
      expect(switches(tester), [true, true]);
      expect((stored.on, loginItem.current), (true, LoginItemState.on));
    });

    testWidgets('should keep what was set when saving fails', (tester) async {
      await pump(tester);
      stored.fails = true;
      loginItem.fails = true;

      await tap(tester, 'Assistant');
      await tap(tester, 'Open at login');

      expect(switches(tester), [false, false]);
      expect(
        find.text('Couldn’t save this setting. Try again.'),
        findsNWidgets(2),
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

    testWidgets('should lead to the system’s settings until it allows '
        'opening at login', (tester) async {
      stored.on = true;
      loginItem.current = LoginItemState.needsApproval;
      await pump(tester);
      expect(find.text('Requires macOS’s permission'), findsOneWidget);

      await tap(tester, 'Open settings');
      expect(loginItem.openedSettings, isTrue);
      loginItem.current = LoginItemState.on;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Starts without a window'), findsOneWidget);
      expect(find.text('Open settings'), findsNothing);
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

final class _LoginItem() implements LoginItem {
  LoginItemState current = LoginItemState.off;
  bool fails = false;
  bool openedSettings = false;

  @override
  Future<LoginItemState> state() async => current;

  @override
  Future<LoginItemState> turn({required bool on}) async {
    if (fails) throw const LoginItemFailure();
    return current = on ? LoginItemState.on : LoginItemState.off;
  }

  @override
  Future<void> openSystemSettings() async => openedSettings = true;
}
