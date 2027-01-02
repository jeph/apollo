import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';
import 'package:apollo/assistant/presentation/assistant_settings_screen.dart';
import 'package:apollo/assistant/presentation/auto_dismiss_controller.dart';
import 'package:apollo/assistant/presentation/pip_hat_page.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/android_control_fakes.dart';
import '../../support/apollo_switches.dart';
import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';
import '../../support/pairing_fakes.dart';

final class _BrokenPreferences implements AssistantPreferencesRepository {
  bool loads = true;

  @override
  Future<bool> maySeeScreen() async =>
      loads ? true : throw const FormatException();

  @override
  Future<void> setMaySeeScreen({required bool allowed}) async =>
      throw const FormatException();
}

void main() {
  group('AssistantSettingsScreen', () {
    late FakeAssistantPlatform platform;
    late MemoryAssistantPreferencesRepository preferences;
    late MemoryAssistantBubbleRepository bubble;
    late MemoryAutoDismissRepository dismissal;
    late FakeAndroidControl androidControl;

    setUp(() {
      dismissal = MemoryAutoDismissRepository();
      platform = FakeAssistantPlatform();
      preferences = MemoryAssistantPreferencesRepository();
      bubble = MemoryAssistantBubbleRepository();
      androidControl = FakeAndroidControl();
    });

    Future<void> pump(
      WidgetTester tester, {
      AssistantPreferencesRepository? repository,
      bool hasAndroidControl = true,
    }) async {
      final live = await memoryLiveSettings();
      final autoDismiss = await AutoDismissController.load(dismissal);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: AssistantSettingsScreen(
            ports: (
              platform: platform,
              preferences: repository ?? preferences,
              bubble: bubble,
              autoDismiss: autoDismiss,
              desktop: null,
              live: live,
              androidControl: hasAndroidControl
                  ? (
                      platform: androidControl,
                      preferences: MemoryAndroidControlPreferencesRepository(),
                    )
                  : null,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> resume(WidgetTester tester) async {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }

    AssistantState needing({bool selected = true, bool screenAccess = true}) =>
        (selected: selected, screenAccess: screenAccess, microphone: true);

    testWidgets('should show everything ready once Android is set up', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('On'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
    });

    testWidgets('should only show what a computer can do, in its words', (
      tester,
    ) async {
      useWindowSize(const Size(400, 2400));
      platform
        ..system = macSystem('⇧⌥Space')
        ..currentState = needing(screenAccess: false);
      await pump(tester, hasAndroidControl: false);
      await tester.pumpAndSettle();

      expect(find.text('Requires macOS’s permission'), findsOneWidget);
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();

      expect(
        find.text('macOS didn’t allow this, so Hermes can’t see your screen.'),
        findsOneWidget,
      );
      expect(find.text('Keep the bubble'), findsOneWidget);
      expect(find.text('Default assistant'), findsNothing);
      expect(find.text('Let Hermes control this device'), findsNothing);
      expect(find.textContaining('Android'), findsNothing);
    });

    testWidgets('should tell when a computer can’t check its settings', (
      tester,
    ) async {
      useWindowSize(const Size(400, 2400));
      platform
        ..system = macSystem('⇧⌥Space')
        ..failure = AssistantFailure.failed;
      await pump(tester, hasAndroidControl: false);
      await tester.pumpAndSettle();
      final error = find.text('Couldn’t check macOS’s settings. Try again.');

      expect(error, findsOneWidget);
      platform.failure = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(error, findsNothing);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('should never ask for a default assistant on a computer', (
      tester,
    ) async {
      useWindowSize(const Size(400, 2400));
      platform
        ..system = macSystem('⇧⌥Space')
        ..failure = AssistantFailure.failed;
      await pump(tester, hasAndroidControl: false);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Live'));
      await tester.pumpAndSettle();

      expect(find.text('Press ⇧⌥Space to talk'), findsOneWidget);
      expect(find.textContaining('default assistant'), findsNothing);
    });

    testWidgets('should open the settings of Live', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Live'));
      await tester.pumpAndSettle();

      expect(find.text('Open in Live'), findsOneWidget);
      expect(
        find.text('Requires Apollo as the default assistant'),
        findsNothing,
      );
    });

    for (final (selected, shown) in [
      (true, findsOneWidget),
      (false, findsNothing),
    ]) {
      testWidgets(
        'should ${selected ? 'offer' : 'hide'} Android control when Apollo is '
        '${selected ? '' : 'not '}the default assistant',
        (tester) async {
          useWindowSize(const Size(400, 2400));
          platform.currentState = needing(selected: selected);
          androidControl = FakeAndroidControl();
          await pump(tester);
          await tester.pumpAndSettle();

          expect(find.text('Let Hermes control this device'), shown);
        },
      );
    }

    testWidgets('should turn on seeing the screen with Android control', (
      tester,
    ) async {
      useWindowSize(const Size(400, 2400));
      preferences.seesScreen = false;
      androidControl = FakeAndroidControl(enabled: true);
      await pump(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Let Hermes control this device'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn on both'));
      await tester.pumpAndSettle();

      expect(preferences.seesScreen, isTrue);
      expect(isSwitchOn(tester, 'Hermes can see my screen'), isTrue);
      expect(isSwitchOn(tester, 'Let Hermes control this device'), isTrue);

      await tester.tap(find.text('Hermes can see my screen'));
      await tester.pumpAndSettle();

      expect(isSwitchOn(tester, 'Let Hermes control this device'), isTrue);
      expect(find.text('Requires “Hermes can see my screen”'), findsOneWidget);
    });

    testWidgets(
      'should open Android settings and show the choice after returning',
      (tester) async {
        platform.currentState = needing(selected: false);
        await pump(tester);

        await tester.tap(find.text('Open settings'));
        await tester.pump();
        expect(platform.settingsOpenings, 1);
        expect(find.text('On'), findsNothing);

        platform.currentState = needing();
        await resume(tester);

        expect(find.text('On'), findsOneWidget);
        expect(find.text('Open settings'), findsNothing);
      },
    );

    testWidgets('should explain when Android settings cannot be opened', (
      tester,
    ) async {
      platform.currentState = needing(selected: false);
      await pump(tester);
      platform.failure = AssistantFailure.failed;

      await tester.tap(find.text('Open settings'));
      await tester.pump();

      expect(
        find.textContaining('Couldn’t open Android’s settings'),
        findsOneWidget,
      );
      expect(find.text('Open settings'), findsOneWidget);
    });

    testWidgets('should save screen access off without asking Android', (
      tester,
    ) async {
      platform.currentState = needing(screenAccess: false);
      await pump(tester);

      await tester.tap(find.text('Hermes can see my screen'));
      await tester.pump();

      expect(preferences.seesScreen, isFalse);
      expect(platform.screenAccessRequests, 0);
      expect(find.text('Allow'), findsNothing);
    });

    testWidgets(
      'should ask Android when screen access is turned on and keep a retry '
      'after a refusal',
      (tester) async {
        preferences.seesScreen = false;
        platform.currentState = needing(screenAccess: false);
        await pump(tester);

        await tester.tap(find.text('Hermes can see my screen'));
        await tester.pump();
        await tester.pump();

        expect(preferences.seesScreen, isTrue);
        expect(platform.screenAccessRequests, 1);
        await resume(tester);
        expect(
          find.textContaining('Android didn’t allow this'),
          findsOneWidget,
        );

        platform.currentState = needing();
        await tester.ensureVisible(find.text('Try again'));
        await tester.pump();
        await tester.tap(find.text('Try again'));
        await tester.pump();

        expect(platform.screenAccessRequests, 2);
        expect(find.textContaining('Android didn’t allow this'), findsNothing);
        expect(find.text('Try again'), findsNothing);
      },
    );

    testWidgets('should offer the prompt when access is on but not granted', (
      tester,
    ) async {
      platform.currentState = needing(screenAccess: false);
      await pump(tester);

      expect(isSwitchOn(tester, 'Hermes can see my screen'), isTrue);
      await tester.ensureVisible(find.text('Allow'));
      await tester.pump();
      await tester.tap(find.text('Allow'));
      await tester.pump();

      expect(platform.screenAccessRequests, 1);
    });

    testWidgets(
      'should ask for the assistant role before screen access because Android '
      'refuses other apps',
      (tester) async {
        preferences.seesScreen = false;
        platform.currentState = needing(selected: false, screenAccess: false);
        await pump(tester);

        await tester.tap(find.text('Hermes can see my screen'));
        await tester.pump();
        await tester.pump();

        expect(platform.screenAccessRequests, 0);
        expect(
          find.text('Requires Apollo as the default assistant'),
          findsOneWidget,
        );
        expect(find.text('Allow'), findsNothing);
      },
    );

    for (final (selected, description) in [
      (true, 'Stays on screen until you dismiss it'),
      (false, 'Requires Apollo as the default assistant'),
    ]) {
      testWidgets('should save that the bubble stays, '
          '${selected ? 'as' : 'before it is'} the assistant', (tester) async {
        platform.currentState = (
          selected: selected,
          screenAccess: true,
          microphone: true,
        );
        await pump(tester);
        expect(isSwitchOn(tester, 'Keep the bubble'), isFalse);

        await tester.tap(find.text('Keep the bubble'));
        await tester.pump();

        expect(bubble.alwaysShown, isTrue);
        expect(isSwitchOn(tester, 'Keep the bubble'), isTrue);
        expect(find.text(description), findsOneWidget);
      });
    }

    group('Auto-dismiss chats', () {
      Future<void> open(WidgetTester tester) async {
        useWindowSize(const Size(400, 2400));
        await pump(tester);
        await tester.tap(find.text('Auto-dismiss chats'));
        await tester.pumpAndSettle();
      }

      testWidgets('should be off at first and offer every time', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await open(tester);

        expect(
          tester.getSemantics(find.text('Off')),
          isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
        );
        for (final time in [
          '5 minutes',
          '10 minutes',
          '15 minutes',
          '30 minutes',
          '1 hour',
          '3 hours',
          '6 hours',
          '1 day',
          '3 days',
          '1 week',
        ]) {
          expect(find.text(time), findsOneWidget);
        }
        semantics.dispose();
      });

      testWidgets('should save the chosen time and turn off again', (
        tester,
      ) async {
        await open(tester);

        await tester.tap(find.text('3 hours'));
        await tester.pump();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        expect(dismissal.stored, const Duration(hours: 3));
        expect(find.text('After 3 hours of inactivity'), findsOneWidget);

        await tester.tap(find.text('Auto-dismiss chats'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Off'));
        await tester.pump();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        expect(dismissal.stored, isNull);
        expect(find.text('Off'), findsOneWidget);
      });

      testWidgets('should keep the old time when the new one is not saved', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        dismissal
          ..stored = const Duration(days: 1)
          ..saves = false;
        await open(tester);

        await tester.tap(find.text('1 week'));
        await tester.pump();

        expect(
          find.text('Couldn’t save this time. Try again.'),
          findsOneWidget,
        );
        expect(
          tester.getSemantics(find.text('1 day')),
          isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
        );
        semantics.dispose();
      });
    });

    testWidgets('should tell which hat Pip wears and when it sleeps', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('No hat'), findsOneWidget);
      expect(find.text('After 8 minutes'), findsOneWidget);
    });

    group('Pip’s hat', () {
      Future<void> open(WidgetTester tester, {double height = 5000}) async {
        useWindowSize(Size(400, height));
        await pump(tester);
        await tester.tap(find.text('Pip’s hat'));
        await tester.pumpAndSettle();
      }

      Set<String> pictures(WidgetTester tester) => {
        for (final image in tester.widgetList<Image>(find.byType(Image)))
          (image.image as AssetImage).assetName,
      };

      Future<void> search(WidgetTester tester, String query) async {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump();
      }

      testWidgets('should have a picture of every hat', (tester) async {
        await open(tester);

        expect(pictures(tester), {
          'assets/bubbles/pip.png',
          for (final hat in PipHat.values.skip(1))
            'assets/bubbles/hats/${hat.name}.webp',
        });
        expect(tester.takeException(), isNull);
      });

      testWidgets('should only load pictures close to the screen', (
        tester,
      ) async {
        await open(tester, height: 800);

        expect(pictures(tester), contains('assets/bubbles/hats/beanie.webp'));
        expect(pictures(tester).length, lessThan(PipHat.values.length / 2));
      });

      testWidgets('should find hats by name, theme and group', (tester) async {
        await open(tester);

        await search(tester, 'viking');
        expect(pictures(tester), {'assets/bubbles/hats/viking.webp'});
        await search(tester, 'CHRISTMAS ');
        expect(pictures(tester), {
          'assets/bubbles/hats/santa.webp',
          'assets/bubbles/hats/antlers.webp',
        });
        await search(tester, 'chefs');
        expect(find.text('Chef’s hat'), findsOneWidget);
        await search(tester, "chef's hat");
        expect(find.text('Chef’s hat'), findsOneWidget);
        await search(tester, 'animals');
        expect(pictures(tester), hasLength(6));
        await search(tester, "Presidents' day");
        expect(pictures(tester), {'assets/bubbles/hats/lincoln.webp'});
        await search(tester, 'seasonal');
        expect(pictures(tester), hasLength(15));
      });

      testWidgets('should say when no hat matches, and show all again', (
        tester,
      ) async {
        await open(tester);

        await search(tester, 'toaster');
        expect(find.text('No hats match “toaster”.'), findsOneWidget);
        expect(find.byType(Image), findsNothing);
        await tester.tap(find.byTooltip('Clear search'));
        await tester.pump();

        expect(pictures(tester), hasLength(PipHat.values.length));
      });

      testWidgets('should put on a hat that was searched for', (tester) async {
        await open(tester);

        await search(tester, 'dino');
        await tester.tap(find.text('Dinosaur hat'));
        await tester.pump();

        expect(bubble.hat, PipHat.dinosaur);
      });

      testWidgets('should put on a hat, show its name and take it off again', (
        tester,
      ) async {
        await open(tester);

        await tester.tap(find.text('Viking helmet'));
        await tester.pump();
        expect(bubble.hat, PipHat.viking);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Viking helmet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('No hat'));
        await tester.pump();

        expect(bubble.hat, PipHat.none);
      });

      testWidgets('should keep the old hat when the new one is not saved', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        bubble
          ..hat = PipHat.fez
          ..savesHat = false;
        await open(tester);

        await tester.tap(find.text('Crown'));
        await tester.pump();

        expect(find.text('Couldn’t save this hat. Try again.'), findsOneWidget);
        expect(
          tester.getSemantics(find.text('Fez')),
          isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
        );
        semantics.dispose();
      });
    });

    group('Pip’s holiday hats', () {
      Future<void> open(WidgetTester tester) async {
        useWindowSize(const Size(400, 5000));
        await pump(tester);
        await tester.tap(find.text('Pip’s hat'));
        await tester.pumpAndSettle();
      }

      for (final every in [null, Duration.zero]) {
        testWidgets('should be off at first and stay on once chosen while Pip '
            '${every == null ? 'keeps its hat' : 'changes hats'}', (
          tester,
        ) async {
          bubble.hatRotation = (every: every, leftOut: {});
          await open(tester);
          expect(isSwitchOn(tester, 'Holiday override'), isFalse);

          await tester.tap(find.text('Holiday override'));
          await tester.pump();
          expect(bubble.holidayOverride, isTrue);
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Pip’s hat'));
          await tester.pumpAndSettle();

          expect(isSwitchOn(tester, 'Holiday override'), isTrue);
        });
      }

      testWidgets('should switch back when that is not saved', (tester) async {
        bubble.savesHolidayOverride = false;
        await open(tester);

        await tester.tap(find.text('Holiday override'));
        await tester.pump();

        expect(isSwitchOn(tester, 'Holiday override'), isFalse);
        expect(
          find.text('Couldn’t save this setting. Try again.'),
          findsOneWidget,
        );
      });
    });

    group('Pip’s birthday cake', () {
      Future<void> open(WidgetTester tester) async {
        useWindowSize(const Size(400, 5000));
        await pump(tester);
        await tester.tap(find.text('Pip’s hat'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Birthday override'));
        await tester.pumpAndSettle();
      }

      Future<void> pick(WidgetTester tester, String label, String value) async {
        await tester.tap(find.byKey(ValueKey(label)));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(value).hitTestable(),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text(value).hitTestable());
        await tester.pumpAndSettle();
      }

      bool canSave(WidgetTester tester) => tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
          .enabled;

      for (final every in [null, Duration.zero]) {
        testWidgets('should be saved and shown while Pip '
            '${every == null ? 'keeps its hat' : 'changes hats'}', (
          tester,
        ) async {
          bubble.hatRotation = (every: every, leftOut: {});
          await open(tester);
          expect(find.text('Remove'), findsNothing);
          expect(canSave(tester), isFalse);

          await pick(tester, 'Month', 'March');
          expect(canSave(tester), isFalse);
          await pick(tester, 'Day', '7');
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
          expect(bubble.storedBirthday, (month: 3, day: 7));
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Pip’s hat'));
          await tester.pumpAndSettle();

          expect(find.text('Wear a birthday cake on March 7'), findsOneWidget);
        });
      }

      testWidgets('should ask for another day in a month without that one', (
        tester,
      ) async {
        bubble.storedBirthday = (month: 3, day: 31);
        await open(tester);

        await pick(tester, 'Month', 'April');
        expect(canSave(tester), isFalse);
        await pick(tester, 'Day', '30');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(bubble.storedBirthday, (month: 4, day: 30));
      });

      testWidgets('should take a leap day and say when it is celebrated', (
        tester,
      ) async {
        bubble.storedBirthday = (month: 1, day: 29);
        await open(tester);
        expect(find.textContaining('February 28'), findsNothing);

        await pick(tester, 'Month', 'February');
        expect(find.textContaining('February 28'), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(bubble.storedBirthday, (month: 2, day: 29));
      });

      testWidgets('should be removed', (tester) async {
        bubble.storedBirthday = (month: 3, day: 7);
        await open(tester);

        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();

        expect(bubble.storedBirthday, isNull);
        expect(
          find.text('Wear a birthday cake on your birthday'),
          findsOneWidget,
        );
      });

      testWidgets('should stay as it was when cancelled', (tester) async {
        bubble.storedBirthday = (month: 3, day: 7);
        await open(tester);

        await pick(tester, 'Month', 'May');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(bubble.storedBirthday, (month: 3, day: 7));
      });

      testWidgets('should say when it is not saved and keep the old one', (
        tester,
      ) async {
        bubble
          ..storedBirthday = (month: 3, day: 7)
          ..savesBirthday = false;
        await open(tester);

        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(
          find.text('Couldn’t save your birthday. Try again.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Birthday override'));
        await tester.pumpAndSettle();

        expect(find.text('March'), findsOneWidget);
        expect(find.text('7'), findsOneWidget);
      });
    });

    group('Pip’s random hats', () {
      Future<void> open(WidgetTester tester) async {
        useWindowSize(const Size(400, 5000));
        await pump(tester);
        await tester.tap(find.text('Pip’s hat'));
        await tester.pumpAndSettle();
      }

      Future<void> choose(WidgetTester tester, String interval) async {
        await tester.tap(find.text('Change hats'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(interval));
        await tester.pump();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }

      void expectChecked(
        WidgetTester tester,
        String hat, {
        required bool checked,
      }) => expect(
        tester.getSemantics(find.text(hat)),
        isSemantics(
          label: hat,
          hasCheckedState: true,
          isChecked: checked,
          isInMutuallyExclusiveGroup: false,
          hasTapAction: true,
        ),
      );

      for (final (label, every, summary) in [
        (
          'Every time you use the assistant',
          Duration.zero,
          'Random, every time you use the assistant',
        ),
        (
          'Every 10 minutes',
          const Duration(minutes: 10),
          'Random, every 10 minutes',
        ),
        (
          'Every 30 minutes',
          const Duration(minutes: 30),
          'Random, every 30 minutes',
        ),
        ('Every hour', const Duration(hours: 1), 'Random, every hour'),
        ('Every 6 hours', const Duration(hours: 6), 'Random, every 6 hours'),
        ('Every day', const Duration(days: 1), 'Random, every day'),
        ('Every week', const Duration(days: 7), 'Random, every week'),
      ]) {
        testWidgets('should save "$label" with all hats', (tester) async {
          await open(tester);
          await choose(tester, label);

          expect(bubble.hatRotation.every, every);
          expect(bubble.hatRotation.leftOut, isEmpty);
          expect(find.text('69 of 69 hats'), findsOneWidget);
          expect(find.text('No hat'), findsNothing);
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          expect(find.text(summary), findsOneWidget);
        });
      }

      testWidgets('should leave out hats and add them again', (tester) async {
        final semantics = tester.ensureSemantics();
        bubble.hatRotation = (every: Duration.zero, leftOut: {PipHat.fez});
        await open(tester);
        expect(find.text('68 of 69 hats'), findsOneWidget);
        expectChecked(tester, 'Fez', checked: false);
        expectChecked(tester, 'Crown', checked: true);

        await tester.tap(find.text('Crown'));
        await tester.tap(find.text('Cowboy hat'));
        await tester.tap(find.text('Fez'));
        await tester.pump();

        expect(bubble.hat, PipHat.none);
        expect(bubble.hatRotation.leftOut, {PipHat.crown, PipHat.cowboy});
        expect(find.text('67 of 69 hats'), findsOneWidget);
        expectChecked(tester, 'Fez', checked: true);
        expectChecked(tester, 'Crown', checked: false);
        semantics.dispose();
      });

      testWidgets('should leave out a hat that was searched for', (
        tester,
      ) async {
        bubble.hatRotation = (every: Duration.zero, leftOut: {});
        await open(tester);

        await tester.enterText(find.byType(TextField), 'santa');
        await tester.pump();
        expect(find.text('Change hats'), findsNothing);
        await tester.tap(find.text('Santa hat'));
        await tester.pump();

        expect(bubble.hatRotation.leftOut, {PipHat.santa});
      });

      testWidgets('should clear all hats to pick a few, and use all again', (
        tester,
      ) async {
        bubble.hatRotation = (every: Duration.zero, leftOut: {});
        await open(tester);

        await tester.tap(find.text('Clear'));
        await tester.pump();
        expect(find.text('No hats to pick from'), findsOneWidget);
        await tester.tap(find.text('Fez'));
        await tester.pump();
        expect(find.text('1 of 69 hats'), findsOneWidget);
        expect(bubble.hatRotation.leftOut, allPipHats.difference({PipHat.fez}));
        await tester.tap(find.text('Use all'));
        await tester.pump();

        expect(bubble.hatRotation.leftOut, isEmpty);
      });

      testWidgets('should show the hat that Pip wears once it keeps it', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        bubble.hatRotation = (every: Duration.zero, leftOut: {PipHat.santa});
        await open(tester);
        bubble.hat = PipHat.viking;

        await choose(tester, 'Never');

        expect(
          tester.getSemantics(find.text('Viking helmet')),
          isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
        );
        expect(bubble.hatRotation.leftOut, {PipHat.santa});
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Viking helmet'), findsOneWidget);
        semantics.dispose();
      });

      testWidgets('should put back every hat of several unsaved taps', (
        tester,
      ) async {
        bubble
          ..hatRotation = (every: Duration.zero, leftOut: {})
          ..savesHatRotation = false;
        await open(tester);

        await tester.tap(find.text('Fez'));
        await tester.tap(find.text('Crown'));
        await tester.pump();

        expect(find.text('69 of 69 hats'), findsOneWidget);
      });

      testWidgets('should put hats back when leaving them out is not saved', (
        tester,
      ) async {
        bubble
          ..hatRotation = (every: Duration.zero, leftOut: {})
          ..savesHatRotation = false;
        await open(tester);

        await tester.tap(find.text('Fez'));
        await tester.pump();
        expect(find.text('Couldn’t save this hat. Try again.'), findsOneWidget);
        expect(find.text('69 of 69 hats'), findsOneWidget);
        await tester.tap(find.text('Clear'));
        await tester.pump();

        expect(
          find.text('Couldn’t save your hats. Try again.'),
          findsOneWidget,
        );
        expect(find.text('69 of 69 hats'), findsOneWidget);
      });
    });

    group('Pip’s sleep', () {
      Future<void> open(WidgetTester tester) async {
        useWindowSize(const Size(400, 1200));
        await pump(tester);
        await tester.tap(find.text('Pip’s sleep'));
        await tester.pumpAndSettle();
      }

      Future<void> choose(WidgetTester tester, String row, String time) async {
        await tester.tap(find.text(row));
        await tester.pumpAndSettle();
        await tester.tap(find.text(time));
        await tester.pump();
      }

      Future<void> goBack(WidgetTester tester) async {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }

      testWidgets('should save both times and show them on the way back', (
        tester,
      ) async {
        await open(tester);

        await choose(tester, 'Gets sleepy', '10 minutes');
        await goBack(tester);
        expect(find.text('After 10 minutes'), findsOneWidget);
        await choose(tester, 'Falls asleep', '1 minute');
        await goBack(tester);
        expect(find.text('1 minute after getting sleepy'), findsOneWidget);
        await goBack(tester);

        expect(bubble.bedtime, (
          awake: const Duration(minutes: 10),
          sleepy: const Duration(minutes: 1),
        ));
        expect(find.text('After 11 minutes'), findsOneWidget);
      });

      for (final (row, time, PipBedtime bedtime, summary) in [
        (
          'Gets sleepy',
          'Never',
          (awake: null, sleepy: defaultPipBedtime.sleepy),
          'Never',
        ),
        (
          'Falls asleep',
          'Never',
          (awake: defaultPipBedtime.awake, sleepy: null),
          'Sleepy after 3 minutes',
        ),
        (
          'Falls asleep',
          'Right away',
          (awake: defaultPipBedtime.awake, sleepy: Duration.zero),
          'After 3 minutes',
        ),
      ]) {
        testWidgets('should say "$summary" for $row: $time', (tester) async {
          await open(tester);

          await choose(tester, row, time);
          await goBack(tester);
          await goBack(tester);

          expect(bubble.bedtime, bedtime);
          expect(find.text(summary), findsOneWidget);
        });
      }

      testWidgets('should not ask when Pip falls asleep if it never gets '
          'sleepy', (tester) async {
        bubble.bedtime = (awake: null, sleepy: null);
        await open(tester);

        await tester.tap(find.text('Falls asleep'));
        await tester.pumpAndSettle();

        expect(find.text('Never'), findsNWidgets(2));
        expect(find.text('Right away'), findsNothing);
      });

      testWidgets('should keep the old time when the new one is not saved', (
        tester,
      ) async {
        const failure = 'Couldn’t save this time. Try again.';
        final semantics = tester.ensureSemantics();
        bubble.savesBedtime = false;
        await open(tester);

        await tester.tap(find.text('Gets sleepy'));
        await tester.pumpAndSettle();
        expect(find.text(failure), findsNothing);
        await tester.tap(find.text('Never'));
        await tester.pump();

        expect(find.text(failure), findsOneWidget);
        expect(
          tester.getSemantics(find.text('3 minutes')),
          isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
        );
        semantics.dispose();
      });
    });

    testWidgets('should put a switch back when saving fails', (tester) async {
      await pump(tester, repository: _BrokenPreferences());

      await tester.tap(find.text('Hermes can see my screen'));
      await tester.pump();

      expect(isSwitchOn(tester, 'Hermes can see my screen'), isTrue);
      expect(
        find.text('Couldn’t save this setting. Try again.'),
        findsOneWidget,
      );
    });

    testWidgets('should recover every row after nothing could be loaded', (
      tester,
    ) async {
      final repository = _BrokenPreferences()..loads = false;
      platform.failure = AssistantFailure.failed;
      await pump(tester, repository: repository);
      expect(find.text('Try again'), findsNWidgets(3));

      platform.failure = null;
      repository.loads = true;
      await tester.tap(find.text('Try again').first);
      await tester.pump();

      expect(find.text('Try again'), findsNothing);
      expect(find.text('On'), findsOneWidget);
      expect(find.byType(ApolloSwitch), findsNWidgets(2));
    });

    testWidgets(
      'should describe each row and action to a screen reader on a narrow '
      'screen with large text',
      (tester) async {
        final semantics = tester.ensureSemantics();
        useWindowSize(const Size(320, 2400));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        platform.currentState = needing(screenAccess: false);
        await pump(tester);

        expect(
          tester.getSemantics(find.text('Keep the bubble')),
          isSemantics(
            label: 'Keep the bubble\nStays on screen until you dismiss it',
            hasToggledState: true,
            isToggled: false,
            hasTapAction: true,
          ),
        );
        expect(
          find.bySemanticsLabel('Allow, Hermes can see my screen'),
          findsOneWidget,
        );
        semantics.dispose();
      },
    );
  });

  group('SettingsScreen', () {
    Future<void> pump(
      WidgetTester tester, {
      AssistantSettingsPorts? assistant,
    }) async {
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: SettingsScreen(
            appearanceController: appearance,
            gateway: buildTestPairedGateway(),
            connection: const ChatConnectionSnapshot.connected(),
            onCheckConnection: () => fail('Unexpected connection check'),
            onPairDifferentGateway: () => fail('Unexpected pairing'),
            onUnpair: () => fail('Unexpected unpair'),
            assistant: assistant,
          ),
        ),
      );
    }

    testWidgets('should open the assistant page where it is supported', (
      tester,
    ) async {
      await pump(
        tester,
        assistant: (
          platform: FakeAssistantPlatform(),
          preferences: MemoryAssistantPreferencesRepository(),
          bubble: MemoryAssistantBubbleRepository(),
          autoDismiss: await memoryAutoDismiss(),
          desktop: null,
          live: await memoryLiveSettings(),
          androidControl: (
            platform: FakeAndroidControl(),
            preferences: MemoryAndroidControlPreferencesRepository(),
          ),
        ),
      );

      await tester.ensureVisible(find.text('Assistant'));
      await tester.tap(find.text('Assistant'));
      await tester.pumpAndSettle();

      expect(find.text('Default assistant'), findsOneWidget);
    });

    testWidgets(
      'should show the assistant and its pages in a dialog on a computer',
      (tester) async {
        useWindowSize(const Size(1180, 780));
        await pump(
          tester,
          assistant: (
            platform: FakeAssistantPlatform()..system = macSystem('⇧⌥Space'),
            preferences: MemoryAssistantPreferencesRepository(),
            bubble: MemoryAssistantBubbleRepository(),
            autoDismiss: await memoryAutoDismiss(),
            desktop: null,
            live: await memoryLiveSettings(),
            androidControl: null,
          ),
        );
        final assistantPage = find.byType(AssistantSettingsScreen);
        final hatPage = find.byType(PipHatPage);
        Future<void> openAssistant() async {
          await tester.ensureVisible(find.text('Assistant'));
          await tester.pump();
          await tester.tap(find.text('Assistant'));
          await tester.pumpAndSettle();
        }

        Future<void> openHats() async {
          await tester.tap(find.text('Pip’s hat'));
          await tester.pumpAndSettle();
        }

        await openAssistant();
        expect(tester.getSize(assistantPage), const Size(430, 680));
        await openHats();
        expect(tester.getSize(hatPage), const Size(430, 680));

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(hatPage, findsNothing);
        expect(assistantPage, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(assistantPage, findsNothing);

        await openAssistant();
        await openHats();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(assistantPage, findsNothing);

        await openAssistant();
        await openHats();
        final command =
            debugDefaultTargetPlatformOverride == TargetPlatform.macOS
            ? LogicalKeyboardKey.meta
            : LogicalKeyboardKey.control;
        await tester.sendKeyDownEvent(command);
        await tester.sendKeyEvent(LogicalKeyboardKey.comma);
        await tester.sendKeyUpEvent(command);
        await tester.pumpAndSettle();
        expect(assistantPage, findsNothing);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }),
    );

    testWidgets('should leave out the assistant where it is unsupported', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Assistant'), findsNothing);
    });
  });
}
