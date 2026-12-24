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

    testWidgets('should start off', (tester) async {
      await pump(tester);

      expect(isOn(tester, _control), isFalse);
      expect(find.text(_serviceOff), findsNothing);
      expect(find.text(_restricted), findsNothing);
    });

    testWidgets('should explain phone control before turning it on', (
      tester,
    ) async {
      await pump(tester);

      await tap(tester, _control);

      expect(
        find.text(
          'While Hermes works on something you asked in the assistant, it can '
          'read whatever is open and operate any app. What it reads goes to '
          'your model provider.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Hermes decides by itself, even to send messages, buy or delete '
          'things. Apollo doesn’t ask first.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Text on the screen can trick it into something you didn’t ask for.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Touching the screen pauses Hermes. Stop ends control.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Apollo never types in password fields or uses permission screens.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('This also turns on'), findsNothing);
      expect(find.textContaining('settings open next'), findsOneWidget);
      expect(preferences.enabled, isFalse);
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
        expect(
          find.text('This also turns on “Hermes can see my screen”.'),
          findsOneWidget,
        );
        await tap(tester, 'Turn on both');

        expect(seesScreen, isTrue);
        expect(preferences.enabled, isTrue);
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
      expect(preferences.enabled, isFalse);
    });

    testWidgets(
      'should say that phone control does not work until Hermes can see the '
      'screen',
      (tester) async {
        platform = FakePhoneControl(enabled: true);
        preferences.enabled = true;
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

      expect(preferences.enabled, isTrue);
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
      expect(preferences.enabled, isFalse);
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
      expect(preferences.enabled, isFalse);
      expect(platform.accessibilityOpenings, 0);
    });

    testWidgets(
      'should open accessibility settings when turned on with the service off',
      (tester) async {
        await pump(tester);

        await tap(tester, _control);
        await tap(tester, 'Turn on');

        expect(preferences.enabled, isTrue);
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

        expect(preferences.enabled, isTrue);
        expect(platform.accessibilityOpenings, 0);
        expect(find.text(_serviceOff), findsNothing);
      },
    );

    testWidgets('should turn off without an explanation', (tester) async {
      platform = FakePhoneControl(enabled: true);
      preferences.enabled = true;
      await pump(tester);

      await tap(tester, _control);

      expect(find.byType(AlertDialog), findsNothing);
      expect(isOn(tester, _control), isFalse);
      expect(preferences.enabled, isFalse);
    });

    testWidgets(
      'should help with a service that is off and a restricted setting',
      (tester) async {
        preferences.enabled = true;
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
      preferences.enabled = true;
      await pump(tester);
      expect(find.text(_serviceOff), findsOneWidget);

      platform.currentState = (supported: true, enabled: true);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text(_serviceOff), findsNothing);
      expect(find.text(_restricted), findsNothing);
    });

    testWidgets('should follow the service while the page is open', (
      tester,
    ) async {
      platform = FakePhoneControl(enabled: true);
      preferences.enabled = true;
      await pump(tester);

      platform.change(enabled: false);
      await tester.pumpAndSettle();
      expect(find.text(_serviceOff), findsOneWidget);

      platform.change(enabled: true);
      await tester.pumpAndSettle();
      expect(find.text(_serviceOff), findsNothing);
    });

    testWidgets(
      'should stay on when accessibility settings could not be opened',
      (tester) async {
        await pump(tester);
        await tap(tester, _control);
        platform.failure = _failure;

        await tap(tester, 'Turn on');

        expect(preferences.enabled, isTrue);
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
      preferences.enabled = true;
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

    testWidgets('should stay on when turning it off was not saved', (
      tester,
    ) async {
      platform = FakePhoneControl(enabled: true);
      preferences.enabled = true;
      await pump(tester);
      preferences.failure = const FormatException();

      await tap(tester, _control);

      expect(isOn(tester, _control), isTrue);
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
      expect(find.byType(ApolloSwitch), findsOneWidget);
    });

    testWidgets('should recover after the settings could not be loaded', (
      tester,
    ) async {
      preferences
        ..enabled = true
        ..failure = const FormatException();
      await pump(tester);
      expect(find.byType(ApolloSwitch), findsNothing);

      preferences.failure = null;
      await tap(tester, 'Try again');

      expect(isOn(tester, _control), isTrue);
      expect(find.text('Try again'), findsNothing);
    });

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
        expect(preferences.enabled, isTrue);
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
