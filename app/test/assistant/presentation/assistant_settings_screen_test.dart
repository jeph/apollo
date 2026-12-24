import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_settings_screen.dart';
import 'package:apollo/assistant/presentation/live_settings_screen.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/live_fakes.dart';
import '../../support/pairing_fakes.dart';
import '../../support/phone_control_fakes.dart';
import '../../support/speech_fakes.dart';

final class _PendingDownload implements SpeechInput {
  final result = Completer<SpeechStatus>();

  @override
  Future<SpeechStatus> status() async => (
    recognition: SpeechRecognition.download,
    language: 'English (United States)',
  );

  @override
  Future<SpeechStatus> downloadLanguage() => result.future;

  @override
  Stream<ListenEvent> listen() => const Stream.empty();

  @override
  Future<void> finish() async {}
}

final class _BrokenPreferences implements AssistantPreferencesRepository {
  bool loads = true;

  @override
  Future<AssistantPreferences> load() async =>
      loads ? defaultAssistantPreferences : throw const FormatException();

  @override
  Future<void> save(AssistantPreferences preferences) async =>
      throw const FormatException();
}

void main() {
  group('AssistantSettingsScreen', () {
    late FakeAssistantPlatform platform;
    late FakeSpeechInput speech;
    late FakeSpeechOutput output;
    late MemoryAssistantPreferencesRepository preferences;
    late MemoryAssistantBubbleRepository bubble;
    late FakePhoneControl phoneControl;

    setUp(() {
      platform = FakeAssistantPlatform();
      speech = FakeSpeechInput();
      output = FakeSpeechOutput();
      preferences = MemoryAssistantPreferencesRepository();
      bubble = MemoryAssistantBubbleRepository();
      phoneControl = FakePhoneControl(supported: false);
    });

    Future<void> pump(
      WidgetTester tester, {
      SpeechInput? speechInput,
      AssistantPreferencesRepository? repository,
      LiveSettingsPorts? live,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: AssistantSettingsScreen(
            ports: (
              platform: platform,
              speech: speechInput ?? speech,
              output: output,
              preferences: repository ?? preferences,
              bubble: bubble,
              live: live,
              phoneControl: (
                platform: phoneControl,
                preferences: MemoryPhoneControlPreferencesRepository(),
              ),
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

    AssistantState needing({
      bool selected = true,
      bool screenAccess = true,
      bool microphone = true,
    }) => (
      supported: true,
      selected: selected,
      screenAccess: screenAccess,
      microphone: microphone,
      open: false,
    );

    testWidgets('should show everything ready once Android is set up', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('On'), findsOneWidget);
      expect(find.text('English (United States)'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Microphone'), findsNothing);
      expect(find.byType(TextButton), findsNothing);
    });

    testWidgets('should have no Live settings while Live is not offered', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Live'), findsNothing);
    });

    testWidgets('should open the settings of Live', (tester) async {
      await pump(
        tester,
        live: (
          settings: await LiveSettings.load(MemoryLivePreferencesRepository()),
          setup: FakeLiveSetup(),
        ),
      );

      await tester.tap(find.text('Live'));
      await tester.pumpAndSettle();

      expect(find.text('Open in Live'), findsOneWidget);
      expect(find.textContaining('default assistant first'), findsNothing);
    });

    for (final (selected, shown) in [
      (true, findsOneWidget),
      (false, findsNothing),
    ]) {
      testWidgets(
        'should ${selected ? 'offer' : 'hide'} phone control when Apollo is '
        '${selected ? '' : 'not '}the default assistant',
        (tester) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(400, 2400);
          addTearDown(tester.view.reset);
          platform.currentState = needing(selected: selected);
          phoneControl = FakePhoneControl();
          await pump(tester);
          await tester.pumpAndSettle();

          expect(find.text('Let Hermes control my phone'), shown);
        },
      );
    }

    testWidgets(
      'should turn on seeing the screen with phone control and keep the other '
      'settings',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(400, 2400);
        addTearDown(tester.view.reset);
        preferences.stored = (
          screenAccess: false,
          sendWhenQuiet: true,
          readAloud: true,
          voice: 'en-gb-x-rjs-local',
        );
        phoneControl = FakePhoneControl(enabled: true);
        await pump(tester);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Let Hermes control my phone'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Turn on both'));
        await tester.pumpAndSettle();

        expect(preferences.stored, (
          screenAccess: true,
          sendWhenQuiet: true,
          readAloud: true,
          voice: 'en-gb-x-rjs-local',
        ));
        expect(switchIn(tester, 'Hermes can see my screen'), isTrue);
        expect(switchIn(tester, 'Let Hermes control my phone'), isTrue);

        await tester.tap(find.text('Hermes can see my screen'));
        await tester.pumpAndSettle();

        expect(switchIn(tester, 'Let Hermes control my phone'), isTrue);
        expect(find.textContaining('Not working'), findsOneWidget);
      },
    );

    testWidgets('should offer nothing to set up below Android 12', (
      tester,
    ) async {
      platform.currentState = (
        supported: false,
        selected: false,
        screenAccess: true,
        microphone: false,
        open: false,
      );
      await pump(tester);

      expect(find.text('Default assistant'), findsOneWidget);
      expect(find.text('Needs Android 12 or later.'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
      expect(find.byType(ApolloSwitch), findsNothing);
      expect(find.text('English (United States)'), findsNothing);
      expect(find.text('Microphone'), findsNothing);
      expect(find.textContaining('Apollo opens the right'), findsNothing);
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
      platform.failure = AssistantFailure.unavailable;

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
      preferences.stored = handsFree;
      platform.currentState = needing(screenAccess: false);
      await pump(tester);

      await tester.tap(find.text('Hermes can see my screen'));
      await tester.pump();

      expect(preferences.stored, (
        screenAccess: false,
        sendWhenQuiet: true,
        readAloud: true,
        voice: null,
      ));
      expect(platform.screenAccessRequests, 0);
      expect(find.text('Allow'), findsNothing);
    });

    testWidgets(
      'should ask Android when screen access is turned on and keep a retry '
      'after a refusal',
      (tester) async {
        preferences.stored = (
          screenAccess: false,
          sendWhenQuiet: false,
          readAloud: true,
          voice: null,
        );
        platform.currentState = needing(screenAccess: false);
        await pump(tester);

        await tester.tap(find.text('Hermes can see my screen'));
        await tester.pump();
        await tester.pump();

        expect(preferences.stored, (
          screenAccess: true,
          sendWhenQuiet: false,
          readAloud: true,
          voice: null,
        ));
        expect(platform.screenAccessRequests, 1);
        await resume(tester);
        expect(
          find.textContaining('Android didn’t allow this'),
          findsOneWidget,
        );

        platform.currentState = needing();
        await tester.tap(find.text('Try again'));
        await tester.pump();

        expect(platform.screenAccessRequests, 2);
        expect(
          find.textContaining('Only while it works on what you asked'),
          findsOneWidget,
        );
        expect(find.text('Try again'), findsNothing);
      },
    );

    testWidgets('should offer the prompt when access is on but not granted', (
      tester,
    ) async {
      platform.currentState = needing(screenAccess: false);
      await pump(tester);

      expect(switchIn(tester, 'Hermes can see my screen'), isTrue);
      await tester.tap(find.text('Allow'));
      await tester.pump();

      expect(platform.screenAccessRequests, 1);
    });

    testWidgets(
      'should ask for the assistant role before screen access because Android '
      'refuses other apps',
      (tester) async {
        preferences.stored = (
          screenAccess: false,
          sendWhenQuiet: false,
          readAloud: true,
          voice: null,
        );
        platform.currentState = needing(selected: false, screenAccess: false);
        await pump(tester);

        await tester.tap(find.text('Hermes can see my screen'));
        await tester.pump();
        await tester.pump();

        expect(platform.screenAccessRequests, 0);
        expect(
          find.textContaining('Make Apollo the default assistant first'),
          findsOneWidget,
        );
        expect(find.text('Allow'), findsNothing);
      },
    );

    testWidgets('should show progress until the language is ready', (
      tester,
    ) async {
      final pending = _PendingDownload();
      await pump(tester, speechInput: pending);

      await tester.tap(find.text('Download'));
      await tester.pump();
      expect(find.text('Downloading…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Download'), findsNothing);

      pending.result.complete((
        recognition: SpeechRecognition.ready,
        language: 'English (United States)',
      ));
      await tester.pump();
      await tester.pump();

      expect(find.text('Ready'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('should offer the download again when Android refuses it', (
      tester,
    ) async {
      speech.currentStatus = (
        recognition: SpeechRecognition.download,
        language: 'Deutsch (Deutschland)',
      );
      await pump(tester);

      await tester.tap(find.text('Download'));
      await tester.pump();

      expect(
        find.text('The download didn’t finish. Try again.'),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Download'), findsOneWidget);
    });

    testWidgets('should leave the progress state when the download fails', (
      tester,
    ) async {
      final pending = _PendingDownload();
      await pump(tester, speechInput: pending);
      await tester.tap(find.text('Download'));
      await tester.pump();

      pending.result.completeError(SpeechFailure.failed);
      await tester.pump();
      await tester.pump();

      expect(
        find.text('The download didn’t finish. Try again.'),
        findsOneWidget,
      );
      expect(find.text('Download'), findsOneWidget);
    });

    testWidgets('should explain the voice message when speech is unsupported', (
      tester,
    ) async {
      speech.currentStatus = (
        recognition: SpeechRecognition.unsupported,
        language: 'Íslenska (Ísland)',
      );
      await pump(tester);

      expect(
        find.text(
          'Not available on this phone. Apollo sends a voice message instead.',
        ),
        findsOneWidget,
      );
      expect(find.text('Download'), findsNothing);
    });

    testWidgets('should show the microphone only until Android allows it', (
      tester,
    ) async {
      platform.currentState = needing(microphone: false);
      await pump(tester);

      await tester.tap(find.text('Allow'));
      await tester.pump();
      expect(platform.microphoneRequests, 1);
      expect(find.textContaining('Android didn’t allow this'), findsOneWidget);

      platform.currentState = needing();
      await resume(tester);

      expect(find.text('Microphone'), findsNothing);
    });

    testWidgets('should save reading aloud without changing screen access', (
      tester,
    ) async {
      preferences.stored = (
        screenAccess: false,
        sendWhenQuiet: false,
        readAloud: true,
        voice: null,
      );
      await pump(tester);

      await tester.tap(find.byType(ApolloSwitch).last);
      await tester.pump();

      expect(preferences.stored, (
        screenAccess: false,
        sendWhenQuiet: false,
        readAloud: false,
        voice: null,
      ));
    });

    testWidgets('should let the words wait until the user wants them sent at '
        'once', (tester) async {
      await pump(tester);
      expect(switchIn(tester, 'Send when I stop talking'), isFalse);

      await tester.tap(find.text('Send when I stop talking'));
      await tester.pump();

      expect(switchIn(tester, 'Send when I stop talking'), isTrue);
      expect(preferences.stored.sendWhenQuiet, isTrue);
      expect(preferences.stored.readAloud, isFalse);
    });

    testWidgets('should keep the other settings when a voice is chosen', (
      tester,
    ) async {
      preferences.stored = (
        screenAccess: false,
        sendWhenQuiet: false,
        readAloud: true,
        voice: null,
      );
      await pump(tester);
      expect(find.text('Automatic'), findsOneWidget);

      await tester.tap(find.text('Voice'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Male 2'));
      await tester.pump();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(preferences.stored, (
        screenAccess: false,
        sendWhenQuiet: false,
        readAloud: true,
        voice: 'en-gb-x-rjs-local',
      ));
      expect(find.text('Male 2, United Kingdom'), findsOneWidget);
    });

    testWidgets('should offer voices only while replies are read aloud', (
      tester,
    ) async {
      await pump(tester);
      expect(switchIn(tester, 'Read replies aloud'), isFalse);
      expect(find.text('Voice'), findsNothing);

      await tester.tap(find.text('Read replies aloud'));
      await tester.pump();

      expect(find.text('Voice'), findsOneWidget);
    });

    testWidgets('should show the automatic voice when the chosen one is gone', (
      tester,
    ) async {
      preferences.stored = (
        screenAccess: true,
        sendWhenQuiet: false,
        readAloud: true,
        voice: 'en-gb-x-old-local',
      );
      await pump(tester);

      expect(find.text('Automatic'), findsOneWidget);
    });

    testWidgets('should not open an empty list of voices', (tester) async {
      preferences.stored = handsFree;
      output.currentVoices = [];
      await pump(tester);

      await tester.tap(find.text('Voice'));
      await tester.pumpAndSettle();

      expect(
        find.text('No offline voices for your phone’s language'),
        findsOneWidget,
      );
    });

    for (final (selected, hint) in [
      (true, ''),
      (false, '. Make Apollo the default assistant first.'),
    ]) {
      testWidgets('should save that the bubble stays, '
          '${selected ? 'as' : 'before it is'} the assistant', (tester) async {
        platform.currentState = (
          supported: true,
          selected: selected,
          screenAccess: true,
          microphone: true,
          open: false,
        );
        await pump(tester);
        expect(switchIn(tester, 'Always show the bubble'), isFalse);

        await tester.tap(find.text('Always show the bubble'));
        await tester.pump();

        expect(bubble.alwaysShown, isTrue);
        expect(switchIn(tester, 'Always show the bubble'), isTrue);
        expect(
          find.text(
            'Also after you leave Apollo. Otherwise it appears once you ask '
            'something$hint',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('should put a switch back when saving fails', (tester) async {
      await pump(tester, repository: _BrokenPreferences());

      await tester.tap(find.text('Read replies aloud'));
      await tester.pump();

      expect(switchIn(tester, 'Read replies aloud'), isFalse);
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
      speech.failure = SpeechFailure.failed;
      await pump(tester, repository: repository);
      expect(find.text('Try again'), findsNWidgets(6));

      platform.failure = null;
      speech.failure = null;
      repository.loads = true;
      await tester.tap(find.text('Try again').first);
      await tester.pump();

      expect(find.text('Try again'), findsNothing);
      expect(find.text('On'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.byType(ApolloSwitch), findsNWidgets(4));
    });

    testWidgets(
      'should describe each row and action to a screen reader on a narrow '
      'screen with large text',
      (tester) async {
        final semantics = tester.ensureSemantics();
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(320, 2400);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        preferences.stored = handsFree;
        platform.currentState = needing(screenAccess: false, microphone: false);
        await pump(tester);

        expect(
          tester.getSemantics(find.text('Read replies aloud')),
          isSemantics(
            label: 'Read replies aloud\nWhen you asked by voice',
            hasToggledState: true,
            isToggled: true,
            hasTapAction: true,
          ),
        );
        expect(
          find.bySemanticsLabel('Allow, Hermes can see my screen'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Allow, Microphone'), findsOneWidget);
        expect(find.bySemanticsLabel('Voice\nAutomatic'), findsOneWidget);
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
          speech: FakeSpeechInput(),
          output: FakeSpeechOutput(),
          preferences: MemoryAssistantPreferencesRepository(),
          bubble: MemoryAssistantBubbleRepository(),
          live: null,
          phoneControl: (
            platform: FakePhoneControl(supported: false),
            preferences: MemoryPhoneControlPreferencesRepository(),
          ),
        ),
      );

      await tester.ensureVisible(find.text('Assistant'));
      await tester.tap(find.text('Assistant'));
      await tester.pumpAndSettle();

      expect(find.text('Default assistant'), findsOneWidget);
    });

    testWidgets('should leave out the assistant where it is unsupported', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Assistant'), findsNothing);
    });
  });
}
