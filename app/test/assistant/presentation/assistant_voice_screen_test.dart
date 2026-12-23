import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_voice_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/speech_fakes.dart';

const SpeechVoice _missing = (
  id: 'en-gb-x-rjs-local',
  accent: 'United Kingdom',
  gender: VoiceGender.male,
  isInstalled: false,
);
const SpeechVoice _arrived = (
  id: 'en-gb-x-rjs-local',
  accent: 'United Kingdom',
  gender: VoiceGender.male,
  isInstalled: true,
);

void main() {
  group('AssistantVoiceScreen', () {
    late FakeSpeechOutput output;
    late List<String?> saved;

    setUp(() {
      output = FakeSpeechOutput();
      saved = [];
    });

    Future<void> pump(
      WidgetTester tester, {
      String? selected,
      Future<void> Function(String?)? onSelected,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: AssistantVoiceScreen(
            output: output,
            voices: output.currentVoices,
            selected: selected,
            onSelected: onSelected ?? (voice) async => saved.add(voice),
          ),
        ),
      );
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.idle();
      await tester.pump();
    }

    Future<void> tap(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await settle(tester);
    }

    void expectSelected(WidgetTester tester, String label) => expect(
      find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(MergeSemantics),
        ),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );

    testWidgets('should number the voices of each accent by what they are', (
      tester,
    ) async {
      await pump(tester);

      final labels = tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .toList();
      expect(labels, [
        'Automatic',
        'Your phone picks the voice',
        'United States',
        'Female 1',
        'United Kingdom',
        'Female 1',
        'Male 1',
        'Voice 1',
        'Male 2',
        'Voice',
      ]);
      expectSelected(tester, 'Automatic');
    });

    testWidgets('should save a voice and let the user hear it', (tester) async {
      await pump(tester);

      await tap(tester, 'Male 2');

      expect(saved, ['en-gb-x-rjs-local']);
      expect(output.spokenVoices, ['en-gb-x-rjs-local']);
      expectSelected(tester, 'Male 2');
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

      output.emit(const Spoken());
      await settle(tester);
      expect(find.byIcon(Icons.volume_up_rounded), findsNothing);
    });

    testWidgets('should go back to the automatic voice', (tester) async {
      await pump(tester, selected: 'en-gb-x-rjs-local');

      await tap(tester, 'Automatic');

      expect(saved, [null]);
      expect(output.spokenVoices, [null]);
      expectSelected(tester, 'Automatic');
    });

    testWidgets('should keep playing when a voice is tapped twice quickly', (
      tester,
    ) async {
      await pump(tester);

      await tester.tap(find.text('Male 1'));
      await tester.tap(find.text('Male 1'));
      await settle(tester);

      expect(output.isSpeaking, isTrue);
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    });

    testWidgets('should stop the sample when the list is left', (tester) async {
      await pump(tester);
      await tap(tester, 'Male 2');

      await tester.pumpWidget(const SizedBox());

      expect(output.isSpeaking, isFalse);
    });

    testWidgets('should stop the sample when the app is left', (tester) async {
      await pump(tester);
      await tap(tester, 'Male 2');

      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();

      expect(output.isSpeaking, isFalse);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('should keep the old voice when saving fails', (tester) async {
      await pump(
        tester,
        selected: 'en-gb-x-gba-local',
        onSelected: (_) async => throw const FormatException(),
      );

      await tap(tester, 'Male 2');

      expect(find.text('Couldn’t save this voice. Try again.'), findsOneWidget);
      expect(output.texts, isEmpty);
    });

    testWidgets('should say when a voice cannot play', (tester) async {
      await pump(tester);
      await tap(tester, 'Male 2');

      output.emit(const SpeechFailed());
      await settle(tester);

      expect(
        find.text('Couldn’t play this voice. Tap to try again.'),
        findsOneWidget,
      );
    });

    group('with a missing voice', () {
      setUp(() => output.currentVoices = [_missing]);

      testWidgets('should download it before playing it', (tester) async {
        final download = output.pendingDownload = Completer();
        await pump(tester);
        expect(find.text('Downloads when you choose it'), findsOneWidget);

        await tap(tester, 'Male 1');
        expect(saved, ['en-gb-x-rjs-local']);
        expect(find.text('Downloading…'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(output.texts, isEmpty);

        download.complete([_arrived]);
        await settle(tester);

        expect(find.text('Downloading…'), findsNothing);
        expect(output.spokenVoices, ['en-gb-x-rjs-local']);
      });

      testWidgets('should offer the download when it was chosen before', (
        tester,
      ) async {
        await pump(tester, selected: 'en-gb-x-rjs-local');

        await tap(tester, 'Not downloaded. Tap to download it.');

        expect(output.downloads, ['en-gb-x-rjs-local']);
      });

      testWidgets('should offer another try when it does not arrive', (
        tester,
      ) async {
        final download = output.pendingDownload = Completer();
        await pump(tester);
        await tap(tester, 'Male 1');

        download.complete([_missing]);
        await settle(tester);

        expect(find.textContaining('Not downloaded yet.'), findsOneWidget);
        expect(output.texts, isEmpty);

        await tap(tester, 'Male 1');
        expect(output.downloads, ['en-gb-x-rjs-local', 'en-gb-x-rjs-local']);
      });

      testWidgets('should stay quiet when another voice was chosen meanwhile', (
        tester,
      ) async {
        final download = output.pendingDownload = Completer();
        await pump(tester);
        await tap(tester, 'Male 1');
        await tap(tester, 'Automatic');

        download.complete([_arrived]);
        await settle(tester);

        expect(output.spokenVoices, [null]);
        expectSelected(tester, 'Automatic');
      });
    });
  });
}
