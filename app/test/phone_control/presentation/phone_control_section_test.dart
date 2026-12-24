import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/phone_control/presentation/phone_control_section.dart';
import 'package:apollo/phone_control/presentation/phone_control_settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/phone_control_fakes.dart';

const _control = 'Let Hermes control my phone';
const _confirm = 'Ask before sending, buying or deleting';
const _serviceOff = 'Accessibility is off';
const _restricted = 'Does Android say “Restricted setting”?';
const _failure = PhoneControlFailure(PhoneControlError.failed);

void main() {
  group('PhoneControlSection', () {
    late FakePhoneControl platform;
    late MemoryPhoneControlPreferencesRepository preferences;
    late bool seesScreen;
    Exception? screenFailure;

    setUp(() {
      seesScreen = true;
      screenFailure = null;
      platform = FakePhoneControl();
      preferences = MemoryPhoneControlPreferencesRepository();
    });

    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(400, 1600),
    }) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: Scaffold(
            body: ListView(
              children: [
                StatefulBuilder(
                  builder: (context, setState) => PhoneControlSection(
                    ports: (platform: platform, preferences: preferences),
                    seesScreen: seesScreen,
                    onTurnOnScreen: () async {
                      if (screenFailure case final failure?) throw failure;
                      setState(() => seesScreen = true);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    Finder switchIn(String title) => find.descendant(
      of: find.ancestor(
        of: find.text(title),
        matching: find.byType(MergeSemantics),
      ),
      matching: find.byType(ApolloSwitch),
    );

    bool isOn(WidgetTester tester, String title) =>
        tester.widget<ApolloSwitch>(switchIn(title)).value;

    testWidgets('should show nothing on an unsupported phone', (tester) async {
      platform = FakePhoneControl(supported: false);
      await pump(tester);

      expect(find.byType(Text), findsNothing);
    });

    testWidgets('should start off and ask before sensitive actions', (
      tester,
    ) async {
      await pump(tester);

      expect(isOn(tester, _control), isFalse);
      expect(isOn(tester, _confirm), isTrue);
      expect(find.text(_serviceOff), findsNothing);
      expect(find.text(_restricted), findsNothing);
      expect(find.text('No apps yet'), findsOneWidget);
    });

    testWidgets('should explain phone control before turning it on', (
      tester,
    ) async {
      await pump(tester);

      await tap(tester, _control);

      expect(
        find.text(
          'While Hermes works on something you asked in the assistant, it can '
          'read whatever is open on your screen. What it reads goes to your '
          'model provider. “Hermes can see my screen” already allows this.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'To operate an app, such as tapping or typing in it, Hermes needs '
          'your approval.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('try to trick Hermes'), findsOneWidget);
      expect(
        find.text(
          'Tap Stop to end control. Dismiss the bubble to end reading too.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('settings open next'), findsOneWidget);
      expect(preferences.stored, (enabled: false, confirmSensitive: true));
      expect(platform.accessibilityOpenings, 0);
    });

    testWidgets(
      'should offer to turn on seeing the screen with phone control',
      (tester) async {
        seesScreen = false;
        await pump(tester);
        expect(
          find.text('Also needs “Hermes can see my screen”, which is off'),
          findsOneWidget,
        );

        await tap(tester, _control);
        expect(find.textContaining('so this turns it on too'), findsOneWidget);
        expect(find.textContaining('already allows this'), findsNothing);
        await tap(tester, 'Turn on both');

        expect(seesScreen, isTrue);
        expect(preferences.stored, (enabled: true, confirmSensitive: true));
        expect(platform.accessibilityOpenings, 1);
        expect(find.textContaining('Hermes can see my screen'), findsNothing);
      },
    );

    testWidgets('should turn on neither setting when the offer is cancelled', (
      tester,
    ) async {
      seesScreen = false;
      await pump(tester);

      await tap(tester, _control);
      await tap(tester, 'Cancel');

      expect(seesScreen, isFalse);
      expect(preferences.stored, (enabled: false, confirmSensitive: true));
    });

    testWidgets(
      'should say that phone control does not work until Hermes can see the '
      'screen',
      (tester) async {
        platform = FakePhoneControl(enabled: true);
        preferences.stored = (enabled: true, confirmSensitive: true);
        seesScreen = false;
        await pump(tester);
        expect(
          find.text('Not working, because “Hermes can see my screen” is off'),
          findsOneWidget,
        );

        await tap(tester, 'Turn on screen access');

        expect(seesScreen, isTrue);
        expect(find.textContaining('Not working'), findsNothing);
        expect(find.text('Turn on screen access'), findsNothing);
      },
    );

    testWidgets('should keep offering screen access when it was not saved', (
      tester,
    ) async {
      platform = FakePhoneControl(enabled: true);
      seesScreen = false;
      screenFailure = const FormatException();
      await pump(tester);

      await tap(tester, _control);
      await tap(tester, 'Turn on both');

      expect(preferences.stored, (enabled: true, confirmSensitive: true));
      expect(
        find.text('Couldn’t turn on “Hermes can see my screen”. Try again.'),
        findsOneWidget,
      );
      expect(find.text('Turn on screen access'), findsOneWidget);
    });

    testWidgets('should leave screen access off when phone control was not '
        'saved', (tester) async {
      seesScreen = false;
      await pump(tester);
      preferences.failure = const FormatException();

      await tap(tester, _control);
      await tap(tester, 'Turn on both');

      expect(seesScreen, isFalse);
      expect(isOn(tester, _control), isFalse);
      expect(
        find.text('Couldn’t save this setting. Try again.'),
        findsOneWidget,
      );
    });

    testWidgets('should stay off when the explanation is cancelled', (
      tester,
    ) async {
      await pump(tester);

      await tap(tester, _control);
      await tap(tester, 'Cancel');

      expect(isOn(tester, _control), isFalse);
      expect(preferences.stored, (enabled: false, confirmSensitive: true));
      expect(platform.accessibilityOpenings, 0);
    });

    testWidgets('should stay off when the explanation is dismissed', (
      tester,
    ) async {
      await pump(tester);

      await tap(tester, _control);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(preferences.stored, (enabled: false, confirmSensitive: true));
      expect(platform.accessibilityOpenings, 0);
    });

    testWidgets(
      'should open accessibility settings when turned on with the service off',
      (tester) async {
        preferences.stored = (enabled: false, confirmSensitive: false);
        await pump(tester);

        await tap(tester, _control);
        await tap(tester, 'Turn on');

        expect(preferences.stored, (enabled: true, confirmSensitive: false));
        expect(platform.accessibilityOpenings, 1);
        expect(isOn(tester, _control), isTrue);
        expect(find.text(_serviceOff), findsOneWidget);
      },
    );

    testWidgets(
      'should not open accessibility settings when the service is on',
      (tester) async {
        platform = FakePhoneControl(enabled: true);
        await pump(tester);

        await tap(tester, _control);
        expect(find.textContaining('settings open next'), findsNothing);
        await tap(tester, 'Turn on');

        expect(preferences.stored, (enabled: true, confirmSensitive: true));
        expect(platform.accessibilityOpenings, 0);
        expect(find.text(_serviceOff), findsNothing);
      },
    );

    testWidgets('should turn off without an explanation', (tester) async {
      platform = FakePhoneControl(enabled: true);
      preferences.stored = (enabled: true, confirmSensitive: false);
      await pump(tester);

      await tap(tester, _control);

      expect(find.byType(AlertDialog), findsNothing);
      expect(isOn(tester, _control), isFalse);
      expect(preferences.stored, (enabled: false, confirmSensitive: false));
    });

    testWidgets(
      'should help with a service that is off and a restricted setting',
      (tester) async {
        preferences.stored = (enabled: true, confirmSensitive: true);
        await pump(tester);

        await tap(tester, 'Open settings');
        await tap(tester, 'Open App info');

        expect(
          find.textContaining('“Allow restricted settings”'),
          findsOneWidget,
        );
        expect(platform.accessibilityOpenings, 1);
        expect(platform.appInfoOpenings, 1);
      },
    );

    testWidgets('should notice the service after returning from settings', (
      tester,
    ) async {
      preferences.stored = (enabled: true, confirmSensitive: true);
      await pump(tester);
      expect(find.text(_serviceOff), findsOneWidget);

      platform
        ..currentState = (supported: true, enabled: true)
        ..apps = [(package: 'org.example.notes', label: 'Notes')];
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text(_serviceOff), findsNothing);
      expect(find.text(_restricted), findsNothing);
      expect(find.text('Notes'), findsOneWidget);
    });

    testWidgets('should follow the service while the page is open', (
      tester,
    ) async {
      platform = FakePhoneControl(enabled: true);
      preferences.stored = (enabled: true, confirmSensitive: true);
      await pump(tester);

      platform.change(enabled: false);
      await tester.pumpAndSettle();
      expect(find.text(_serviceOff), findsOneWidget);

      platform.change(enabled: true);
      await tester.pumpAndSettle();
      expect(find.text(_serviceOff), findsNothing);
    });

    testWidgets('should save asking without turning phone control on', (
      tester,
    ) async {
      await pump(tester);

      await tap(tester, _confirm);

      expect(isOn(tester, _confirm), isFalse);
      expect(preferences.stored, (enabled: false, confirmSensitive: false));
    });

    testWidgets('should remove only the chosen app', (tester) async {
      platform.apps = [
        (package: 'com.google.android.gm', label: 'Gmail'),
        (package: 'org.example.notes', label: 'Notes'),
      ];
      await pump(tester);

      await tester.tap(find.bySemanticsLabel('Remove, Gmail'));
      await tester.pumpAndSettle();

      expect(platform.apps, [(package: 'org.example.notes', label: 'Notes')]);
      expect(find.text('Gmail'), findsNothing);
      expect(find.text('Notes'), findsOneWidget);
    });

    testWidgets('should show the empty state after the last app is removed', (
      tester,
    ) async {
      platform.apps = [(package: 'org.example.notes', label: 'Notes')];
      await pump(tester);

      await tap(tester, 'Remove');

      expect(find.text('No apps yet'), findsOneWidget);
    });

    testWidgets('should keep an app that could not be removed', (tester) async {
      platform.apps = [(package: 'org.example.notes', label: 'Notes')];
      await pump(tester);
      platform.failure = _failure;

      await tap(tester, 'Remove');

      expect(find.text('Notes'), findsOneWidget);
      expect(find.text('Couldn’t remove this app. Try again.'), findsOneWidget);
    });

    testWidgets(
      'should stay on when accessibility settings could not be opened',
      (tester) async {
        await pump(tester);
        await tap(tester, _control);
        platform.failure = _failure;

        await tap(tester, 'Turn on');

        expect(preferences.stored, (enabled: true, confirmSensitive: true));
        expect(isOn(tester, _control), isTrue);
        expect(
          find.textContaining('Couldn’t open Android’s settings'),
          findsOneWidget,
        );
      },
    );

    testWidgets('should explain when App info could not be opened', (
      tester,
    ) async {
      preferences.stored = (enabled: true, confirmSensitive: true);
      await pump(tester);
      platform.failure = _failure;

      await tap(tester, 'Open App info');

      expect(find.textContaining('Couldn’t open App info'), findsOneWidget);
    });

    testWidgets('should not open settings when turning on was not saved', (
      tester,
    ) async {
      await pump(tester);
      preferences.failure = const FormatException();

      await tap(tester, _control);
      await tap(tester, 'Turn on');

      expect(isOn(tester, _control), isFalse);
      expect(platform.accessibilityOpenings, 0);
      expect(
        find.text('Couldn’t save this setting. Try again.'),
        findsOneWidget,
      );
    });

    testWidgets('should keep asking when turning that off was not saved', (
      tester,
    ) async {
      await pump(tester);
      preferences.failure = const FormatException();

      await tap(tester, _confirm);

      expect(isOn(tester, _confirm), isTrue);
      expect(
        find.text('Couldn’t save this setting. Try again.'),
        findsOneWidget,
      );
    });

    testWidgets('should recover after a failing channel', (tester) async {
      platform.failure = _failure;
      await pump(tester);
      expect(
        find.text('Couldn’t check Android’s settings. Try again.'),
        findsOneWidget,
      );
      expect(find.byType(ApolloSwitch), findsNothing);

      platform.failure = null;
      await tap(tester, 'Try again');

      expect(find.text('Try again'), findsNothing);
      expect(find.byType(ApolloSwitch), findsNWidgets(2));
    });

    testWidgets('should recover after the settings could not be loaded', (
      tester,
    ) async {
      preferences
        ..stored = (enabled: true, confirmSensitive: false)
        ..failure = const FormatException();
      await pump(tester);
      expect(find.byType(ApolloSwitch), findsNothing);

      preferences.failure = null;
      await tester.tap(find.text('Try again').first);
      await tester.pumpAndSettle();

      expect(isOn(tester, _control), isTrue);
      expect(isOn(tester, _confirm), isFalse);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets(
      'should fit long app names on a narrow screen with large text',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        const longName =
            'Donaudampfschifffahrtselektrizitätenhauptbetriebswerkbauunter'
            'beamtengesellschaft Messenger for Work and Family';
        platform.apps = [(package: 'org.example.long', label: longName)];
        preferences.stored = (enabled: true, confirmSensitive: true);
        await pump(tester, size: const Size(320, 3200));
        expect(find.text(longName), findsOneWidget);
        expect(find.bySemanticsLabel('Remove, $longName'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'should keep the explanation readable on a small screen with large text',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        seesScreen = false;
        await pump(tester, size: const Size(320, 640));

        await tap(tester, _control);
        await tester.ensureVisible(find.textContaining('settings open next'));
        await tester.pumpAndSettle();
        await tap(tester, 'Turn on both');

        expect(tester.takeException(), isNull);
        expect(preferences.stored, (enabled: true, confirmSensitive: true));
      },
    );
  });

  group('PhoneControlSettingsController', () {
    test('should ignore an older answer that arrives late', () async {
      final olderState = Completer<PhoneControlState>();
      final newerState = Completer<PhoneControlState>();
      final platform = FakePhoneControl()
        ..slowStates.addAll([olderState.future, newerState.future]);
      final controller = PhoneControlSettingsController((
        platform: platform,
        preferences: MemoryPhoneControlPreferencesRepository(),
      ), saveScreenOn: () async {});
      addTearDown(controller.dispose);

      final older = controller.refresh();
      final newer = controller.refresh();
      newerState.complete((supported: true, enabled: true));
      await newer;
      olderState.complete((supported: true, enabled: false));
      await older;

      expect(controller.state, (supported: true, enabled: true));
    });
  });
}
