import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/chat/presentation/voice_button.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Recorder implements VoiceRecorder, VoiceRecording {
  final clip = OutgoingAttachment(
    name: 'voice-1.m4a',
    mimeType: 'audio/mp4',
    bytes: Uint8List.fromList([1, 2, 3]),
  );
  final sent = <OutgoingAttachment>[];
  final errors = <String>[];
  bool discarded = false;
  Completer<void>? pending;
  MicrophoneAccess access = MicrophoneAccess.enabled;

  @override
  Future<({VoiceRecording? recording, MicrophoneAccess access})> start() async {
    await pending?.future;
    return (
      recording: access == MicrophoneAccess.enabled ? this : null,
      access: access,
    );
  }

  @override
  Future<OutgoingAttachment> finish() async => clip;

  @override
  Future<void> cancel() async => discarded = true;

  Future<void> show(
    WidgetTester tester, {
    ValueNotifier<AppWindowState?>? window,
  }) async {
    final state = window ?? ValueNotifier(null);
    await tester.pumpWidget(
      WindowStateScope(
        state: state,
        child: MaterialApp(
          theme: ApolloTheme.dark(),
          home: Scaffold(
            body: Center(
              child: VoiceButton(
                enabled: true,
                recorder: () => this,
                onRecorded: sent.add,
                onError: (error) {
                  if (error != null) errors.add(error);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<TestGesture> hold(WidgetTester tester) async {
    await show(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(VoiceButton)),
    );
    await tester.pump();
    return gesture;
  }
}

void main() {
  group('Voice messages', () {
    testWidgets(
      'should discard a late startup when the second click stops recording',
      (tester) async {
        final recorder = _Recorder()..pending = Completer<void>();
        await recorder.show(tester);
        await tester.tap(find.byType(VoiceButton));
        await tester.pump();
        await tester.tap(find.byType(VoiceButton));
        recorder.pending!.complete();
        await tester.pumpAndSettle();
        expect(recorder.discarded, isTrue);
        expect(recorder.sent, isEmpty);
        expect(
          find.bySemanticsLabel('Click to record a voice message'),
          findsOneWidget,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets('should cancel desktop recording when the app loses focus', (
      tester,
    ) async {
      final recorder = _Recorder();
      await recorder.show(tester);
      await tester.tap(find.byType(VoiceButton));
      await tester.pump(const Duration(seconds: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(recorder.discarded, isTrue);
      expect(recorder.sent, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('should cancel recording when another window gets the focus', (
      tester,
    ) async {
      final window = ValueNotifier<AppWindowState?>((
        isVisible: true,
        hasFocus: true,
      ));
      addTearDown(window.dispose);
      final recorder = _Recorder();
      await recorder.show(tester, window: window);
      await tester.tap(find.byType(VoiceButton));
      await tester.pump(const Duration(seconds: 1));
      window.value = (isVisible: true, hasFocus: false);
      await tester.pumpAndSettle();
      expect(recorder.discarded, isTrue);
      expect(recorder.sent, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('should send one recording on release after half a second', (
      tester,
    ) async {
      final recorder = _Recorder();
      final hold = await recorder.hold(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(recorder.sent, isEmpty);
      await hold.up();
      await tester.pumpAndSettle();
      expect(recorder.sent, [recorder.clip]);
    });

    testWidgets('should discard a short press without sending', (tester) async {
      final recorder = _Recorder();
      final hold = await recorder.hold(tester);
      await tester.pump(const Duration(milliseconds: 499));
      await hold.up();
      await tester.pumpAndSettle();
      expect(recorder.discarded, isTrue);
      expect(recorder.sent, isEmpty);
    });

    testWidgets('should cancel a recording when sliding left', (tester) async {
      final recorder = _Recorder();
      final hold = await recorder.hold(tester);
      await tester.pump(const Duration(seconds: 1));
      await hold.moveBy(const Offset(-80, 0));
      await hold.up();
      await tester.pumpAndSettle();
      expect(recorder.discarded, isTrue);
      expect(recorder.sent, isEmpty);
    });

    testWidgets('should discard late microphone startup after release', (
      tester,
    ) async {
      final recorder = _Recorder()..pending = Completer<void>();
      final hold = await recorder.hold(tester);
      await tester.pump(const Duration(seconds: 1));
      await hold.up();
      recorder.pending!.complete();
      await tester.pumpAndSettle();
      expect(recorder.discarded, isTrue);
      expect(recorder.sent, isEmpty);
    });

    for (final (access, explanation) in [
      (MicrophoneAccess.denied, 'microphone access'),
      (MicrophoneAccess.usedByLive, 'Hang up to record'),
    ]) {
      testWidgets('should explain $access without sending', (tester) async {
        final recorder = _Recorder()..access = access;
        final hold = await recorder.hold(tester);
        await hold.up();
        await tester.pumpAndSettle();
        expect(recorder.errors.single, contains(explanation));
        expect(recorder.sent, isEmpty);
      });
    }
  });
}
