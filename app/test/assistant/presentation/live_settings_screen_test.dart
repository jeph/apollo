import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/presentation/live_settings_screen.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../live/domain/fake_headset.dart';
import '../../support/apollo_switches.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';

void main() {
  group('LiveSettingsScreen', () {
    late MemoryLivePreferencesRepository preferences;
    late FakeLiveSetup setup;
    late FakeHeadset headset;

    setUp(() {
      preferences = MemoryLivePreferencesRepository();
      setup = FakeLiveSetup();
      headset = FakeHeadset();
    });

    Future<void> pump(
      WidgetTester tester, {
      String gesture = 'Hold the power button',
      bool hasHeadset = true,
      bool isDefaultAssistant = true,
      double textScale = 1,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: child!,
          ),
          home: LiveSettingsScreen(
            ports: (
              settings: await LiveSettings.load(preferences),
              setup: setup,
              headset: hasHeadset ? headset : null,
            ),
            gesture: gesture,
            isDefaultAssistant: isDefaultAssistant,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('should show that Hermes is signed in to ChatGPT', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Signed in. Live uses your plan.'), findsOneWidget);
      expect(find.text('Check again'), findsNothing);
    });

    testWidgets('should say how to sign in and notice when it was done', (
      tester,
    ) async {
      setup.setup = (
        isSignedIn: false,
        voices: ['juniper'],
        defaultVoice: 'juniper',
      );
      await pump(tester);
      expect(find.textContaining('hermes auth add openai-codex'), findsOne);

      setup.setup = (
        isSignedIn: true,
        voices: ['juniper'],
        defaultVoice: 'juniper',
      );
      await tester.tap(find.text('Check again'));
      await tester.pumpAndSettle();

      expect(find.text('Signed in. Live uses your plan.'), findsOneWidget);
    });

    testWidgets('should not claim a sign-in that Hermes cannot tell', (
      tester,
    ) async {
      setup.setup = (
        isSignedIn: null,
        voices: ['juniper'],
        defaultVoice: 'juniper',
      );
      await pump(tester);

      expect(find.text('Sign-in status unknown'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
    });

    for (final (failure, reason) in [
      (LiveSetupFailure.offline, 'Apollo isn’t connected to Hermes'),
      (LiveSetupFailure.failed, 'Couldn’t ask Hermes about ChatGPT'),
    ]) {
      testWidgets('should keep the switches usable and say: $reason', (
        tester,
      ) async {
        setup.failure = failure;
        await pump(tester);

        await tester.tap(find.text('Open in Live'));
        await tester.pumpAndSettle();

        expect(find.text(reason), findsOneWidget);
        expect(find.text('Choose'), findsNothing);
        expect(preferences.stored.opensInLive, isTrue);
      });
    }

    testWidgets('should save the voice that was chosen', (tester) async {
      preferences.stored = (opensInLive: true, voice: null, quietTime: null);
      await pump(tester);
      expect(find.text('Juniper'), findsOneWidget);

      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sol'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Sol'), findsOneWidget);
      expect(preferences.stored, (
        opensInLive: true,
        voice: 'sol',
        quietTime: null,
      ));
    });

    testWidgets('should keep the old voice when the new one is not saved', (
      tester,
    ) async {
      preferences.saves = false;
      await pump(tester);
      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sol'));
      await tester.pumpAndSettle();

      expect(find.text('Couldn’t save this voice. Try again.'), findsOne);
      expect(
        tester.getSemantics(find.text('Juniper')),
        isSemantics(isChecked: true),
      );
    });

    testWidgets('should show the voice calls use when the chosen one is gone', (
      tester,
    ) async {
      preferences.stored = (
        opensInLive: false,
        voice: 'cove',
        quietTime: const Duration(minutes: 2),
      );
      await pump(tester);

      expect(find.text('Juniper'), findsOneWidget);
      expect(find.text('Cove'), findsNothing);
    });

    testWidgets('should switch only what was tapped', (tester) async {
      preferences.stored = (
        opensInLive: false,
        voice: 'sol',
        quietTime: const Duration(minutes: 10),
      );
      await pump(tester);

      await tester.tap(find.text('Open in Live'));
      await tester.pumpAndSettle();

      expect(isSwitchOn(tester, 'Open in Live'), isTrue);
      expect(preferences.stored, (
        opensInLive: true,
        voice: 'sol',
        quietTime: const Duration(minutes: 10),
      ));
    });

    for (final (choice, quietTime, description) in [
      ('1 minute', const Duration(minutes: 1), 'After 1 minute'),
      ('30 minutes', const Duration(minutes: 30), 'After 30 minutes'),
      ('Never', null, 'Never'),
    ]) {
      testWidgets('should save $choice as the quiet time', (tester) async {
        preferences.stored = (
          opensInLive: true,
          voice: 'sol',
          quietTime: const Duration(minutes: 2),
        );
        await pump(tester);

        await tester.tap(find.text('Hang up when it’s quiet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        expect(find.text(description), findsOneWidget);
        expect(preferences.stored, (
          opensInLive: true,
          voice: 'sol',
          quietTime: quietTime,
        ));
      });
    }

    testWidgets('should leave a switch as it was when it is not saved', (
      tester,
    ) async {
      preferences.saves = false;
      await pump(tester);

      await tester.tap(find.text('Open in Live'));
      await tester.pumpAndSettle();

      expect(isSwitchOn(tester, 'Open in Live'), isFalse);
      expect(find.text('Couldn’t save this setting. Try again.'), findsOne);
    });

    testWidgets(
      'should say that the power button needs the default assistant',
      (tester) async {
        await pump(tester, isDefaultAssistant: false);

        expect(
          find.text('Requires Apollo as the default assistant'),
          findsOneWidget,
        );
      },
    );

    testWidgets('should leave out the headset button where there is none', (
      tester,
    ) async {
      await pump(tester, gesture: 'Press ⇧⌥Space', hasHeadset: false);

      expect(find.text('Press ⇧⌥Space to talk'), findsOneWidget);
      expect(find.text('Hang up when it’s quiet'), findsOneWidget);
      expect(find.text('Headset button'), findsNothing);
    });

    testWidgets('should turn the headset button on and show what locks it', (
      tester,
    ) async {
      await pump(tester);
      final before = find.text('Use while locked').evaluate().length;

      await tester.scrollUntilVisible(find.text('Headset button'), 200);
      await tester.tap(find.text('Headset button'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Use while locked'), 200);
      await tester.tap(find.text('Use while locked'));
      await tester.pumpAndSettle();

      expect(before, 0);
      expect(headset.settings, (isOn: true, worksLocked: true));
      expect(isSwitchOn(tester, 'Use while locked'), isTrue);
    });

    testWidgets('should say what to allow when the headset button stays off', (
      tester,
    ) async {
      headset.isAllowed = false;
      await pump(tester);

      await tester.scrollUntilVisible(find.text('Headset button'), 200);
      await tester.tap(find.text('Headset button'));
      await tester.pumpAndSettle();
      // As after Android's question.
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.textContaining('Nearby devices'), findsOneWidget);
      expect(isSwitchOn(tester, 'Headset button'), isFalse);
    });

    testWidgets('should turn the headset button off again', (tester) async {
      headset.settings = (isOn: true, worksLocked: true);
      await pump(tester);

      await tester.scrollUntilVisible(find.text('Headset button'), 200);
      await tester.tap(find.text('Headset button'));
      await tester.pumpAndSettle();

      expect(headset.settings.isOn, isFalse);
      expect(find.text('Use while locked'), findsNothing);
    });

    testWidgets('should fit a small screen with the largest font', (
      tester,
    ) async {
      useWindowSize(const Size(320, 640));
      setup.setup = (
        isSignedIn: false,
        voices: ['juniper'],
        defaultVoice: 'juniper',
      );

      await pump(tester, textScale: 2);
      await tester.scrollUntilVisible(find.text('Headset button'), 200);

      expect(tester.takeException(), isNull);
    });
  });
}
