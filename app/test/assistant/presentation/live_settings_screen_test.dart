import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/presentation/live_settings_screen.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/live_fakes.dart';

void main() {
  group('LiveSettingsScreen', () {
    late MemoryLivePreferencesRepository preferences;
    late FakeLiveSetup setup;

    setUp(() {
      preferences = MemoryLivePreferencesRepository();
      setup = FakeLiveSetup();
    });

    Future<void> pump(
      WidgetTester tester, {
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
            ),
            isDefaultAssistant: isDefaultAssistant,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    bool switchIn(WidgetTester tester, String title) => tester
        .widget<ApolloSwitch>(
          find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(MergeSemantics),
            ),
            matching: find.byType(ApolloSwitch),
          ),
        )
        .value;

    testWidgets('should show that Hermes is signed in to ChatGPT', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Signed in on your Hermes computer'), findsOneWidget);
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

      expect(find.text('Signed in on your Hermes computer'), findsOneWidget);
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

      expect(find.textContaining('Hermes can’t tell'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
    });

    for (final (failure, reason) in [
      (LiveSetupFailure.offline, 'Apollo isn’t connected to Hermes'),
      (
        LiveSetupFailure.outdated,
        'Live needs a newer Hermes. Update Hermes and its Apollo plugin on '
            'your Hermes computer.',
      ),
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
      preferences.stored = (
        opensInLive: true,
        voice: null,
        hangsUpWhenQuiet: false,
      );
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
        hangsUpWhenQuiet: false,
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
        hangsUpWhenQuiet: true,
      );
      await pump(tester);

      expect(find.text('Juniper'), findsOneWidget);
      expect(find.text('Cove'), findsNothing);
    });

    testWidgets('should switch only what was tapped', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Hang up when it’s quiet'));
      await tester.pumpAndSettle();

      expect(switchIn(tester, 'Hang up when it’s quiet'), isFalse);
      expect(switchIn(tester, 'Open in Live'), isFalse);
      expect(preferences.stored, (
        opensInLive: false,
        voice: null,
        hangsUpWhenQuiet: false,
      ));
    });

    testWidgets('should leave a switch as it was when it is not saved', (
      tester,
    ) async {
      preferences.saves = false;
      await pump(tester);

      await tester.tap(find.text('Open in Live'));
      await tester.pumpAndSettle();

      expect(switchIn(tester, 'Open in Live'), isFalse);
      expect(find.text('Couldn’t save this setting. Try again.'), findsOne);
    });

    testWidgets(
      'should say that the power button needs the default assistant',
      (tester) async {
        await pump(tester, isDefaultAssistant: false);

        expect(find.textContaining('default assistant first'), findsOneWidget);
      },
    );

    testWidgets('should fit a small screen with the largest font', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      setup.setup = (
        isSignedIn: false,
        voices: ['juniper'],
        defaultVoice: 'juniper',
      );

      await pump(tester, textScale: 2);
      await tester.scrollUntilVisible(find.textContaining('Live counts'), 200);

      expect(tester.takeException(), isNull);
    });
  });
}
