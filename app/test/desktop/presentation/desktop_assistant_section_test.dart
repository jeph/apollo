import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/domain/assistant_switch.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:apollo/desktop/domain/login_item.dart';
import 'package:apollo/desktop/presentation/assistant_shortcut.dart';
import 'package:apollo/desktop/presentation/desktop_assistant_section.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/shortcut_fakes.dart';

const _usual = KeyCombination(
  key: 0x7002c,
  name: 'Space',
  alt: true,
  shift: true,
);

void main() {
  group('DesktopAssistantSection', () {
    late _Switch stored;
    late _LoginItem loginItem;
    late FakeGlobalShortcut system;
    late MemoryShortcutRepository keys;
    late AssistantShortcut shortcut;
    late ValueNotifier<AppWindowState?> window;

    setUp(() {
      stored = _Switch();
      window = ValueNotifier((isVisible: true, hasFocus: true));
      addTearDown(window.dispose);
      loginItem = _LoginItem();
      system = FakeGlobalShortcut();
      keys = MemoryShortcutRepository();
      shortcut = AssistantShortcut(
        system: system,
        repository: keys,
        usual: _usual,
      );
      addTearDown(shortcut.dispose);
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: Scaffold(
            body: WindowStateScope(
              state: window,
              child: DesktopAssistantSection(
                ports: (
                  assistant: await AssistantSwitchController.load(stored),
                  shortcut: shortcut,
                  loginItem: loginItem,
                ),
                system: macSystem('⇧⌥Space'),
              ),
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
      system.taken.add(_usual);
      await pump(tester);

      await shortcut.turn(on: true);
      await tester.pump();

      expect(
        find.text('macOS or another app already uses ⇧⌥Space.'),
        findsOneWidget,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    group('recording a shortcut', () {
      Future<void> press(
        WidgetTester tester,
        LogicalKeyboardKey key, {
        List<LogicalKeyboardKey> held = const [],
      }) async {
        for (final modifier in held) {
          await tester.sendKeyDownEvent(modifier);
        }
        await tester.sendKeyEvent(key);
        for (final modifier in held) {
          await tester.sendKeyUpEvent(modifier);
        }
        await tester.pumpAndSettle();
      }

      const control = LogicalKeyboardKey.controlLeft;
      const command = LogicalKeyboardKey.metaLeft;
      const recorded = KeyCombination(
        key: 0x7000e,
        name: 'K',
        control: true,
        meta: true,
      );

      Future<void> start(WidgetTester tester) async {
        await shortcut.turn(on: true);
        await pump(tester);
        await tap(tester, 'Shortcut');
        expect(
          find.text('Press the new shortcut, or Esc to cancel'),
          findsOneWidget,
        );
        expect(system.claimed, isNull);
      }

      testWidgets('should use and keep the new one, and go back', (
        tester,
      ) async {
        await start(tester);

        await press(tester, LogicalKeyboardKey.keyK, held: [control, command]);

        expect(find.text('⌃⌘K'), findsOneWidget);
        expect(find.textContaining('Press ⌃⌘K to ask'), findsOneWidget);
        expect((system.claimed, keys.keys), (recorded, recorded));

        await tap(tester, 'Use ⇧⌥Space');

        expect(find.text('Use ⇧⌥Space'), findsNothing);
        expect((system.claimed, keys.keys), (_usual, _usual));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets('should refuse keys that other apps need and go on', (
        tester,
      ) async {
        await start(tester);

        await press(tester, LogicalKeyboardKey.keyK, held: [command]);

        expect(find.textContaining('Other apps need ⌘K.'), findsOneWidget);
        expect((system.claimed, keys.keys), (null, null));
        await press(tester, LogicalKeyboardKey.keyK, held: [control, command]);
        expect(system.claimed, recorded);
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets(
        'should keep the old one when the system refuses the new one',
        (tester) async {
          system.taken.add(recorded);
          await start(tester);

          await press(
            tester,
            LogicalKeyboardKey.keyK,
            held: [control, command],
          );

          expect(
            find.text('macOS or another app already uses ⌃⌘K.'),
            findsOneWidget,
          );
          expect((system.claimed, shortcut.keys), (_usual, _usual));
        },
        variant: TargetPlatformVariant.only(TargetPlatform.macOS),
      );

      testWidgets('should keep the old one when the new one is not saved', (
        tester,
      ) async {
        keys.fails = true;
        await start(tester);

        await press(tester, LogicalKeyboardKey.keyK, held: [control, command]);

        expect(
          find.text('Couldn’t save this setting. Try again.'),
          findsOneWidget,
        );
        expect((system.claimed, shortcut.keys), (_usual, _usual));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      for (final (way, stop) in [
        (
          'Esc',
          (WidgetTester tester) => press(tester, LogicalKeyboardKey.escape),
        ),
        (
          'leaving the page',
          (WidgetTester tester) => tester.pumpWidget(const SizedBox()),
        ),
        (
          'going on elsewhere',
          (WidgetTester tester) async {
            FocusManager.instance.primaryFocus!.unfocus();
            await tester.pumpAndSettle();
          },
        ),
        (
          'closing the window',
          (WidgetTester tester) async {
            window.value = (isVisible: false, hasFocus: false);
            await tester.pumpAndSettle();
          },
        ),
      ]) {
        testWidgets('should keep the old one after $way', (tester) async {
          await start(tester);

          await stop(tester);

          expect((system.claimed, keys.keys), (_usual, null));
        }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
      }

      testWidgets('should not take the keys while the assistant is off', (
        tester,
      ) async {
        await pump(tester);
        await tap(tester, 'Shortcut');

        await press(tester, LogicalKeyboardKey.keyK, held: [control, command]);

        expect((system.claimed, keys.keys), (null, recorded));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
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
