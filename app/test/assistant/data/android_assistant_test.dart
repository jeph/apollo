import 'dart:async';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/data/android_assistant.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidAssistant', () {
    const channel = MethodChannel('apollo/assistant');
    const closedState = {
      'selected': true,
      'screenAccess': 'granted',
      'microphone': 'needed',
      'open': false,
    };
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late AndroidAssistant assistant;
    late List<MethodCall> calls;
    late List<AssistantEvent> events;

    void answer(FutureOr<Object?> Function() result) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return await result();
      });
    }

    Future<void> send(String method, [Object? arguments]) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          null,
        );

    Map<String, Object?> opening({
      required bool resume,
      bool startsOver = false,
      bool open = true,
      String? chat,
    }) => {
      'resume': resume,
      'startsOver': startsOver,
      'open': open,
      'chat': chat,
    };

    setUp(() {
      calls = [];
      events = [];
      assistant = AndroidAssistant(channel);
      final subscription = assistant.events.listen(events.add);
      addTearDown(subscription.cancel);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    for (final (method, invoke) in [
      ('state', () => assistant.state()),
      ('openAssistantSettings', () => assistant.openAssistantSettings()),
      ('requestScreenAccess', () => assistant.requestScreenAccess()),
    ]) {
      test('should return the state reported by $method', () async {
        answer(() => closedState);

        expect(await invoke(), (
          selected: true,
          screenAccess: true,
          microphone: false,
          open: false,
        ));
        expect(calls, [isMethodCall(method, arguments: null)]);
      });
    }

    test('should tell a refusal from one that Android made final', () async {
      final answers = ['granted', 'denied', 'blocked'].iterator;
      answer(() => (answers..moveNext()).current);

      expect([
        for (var i = 0; i < 3; i++) await assistant.requestMicrophone(),
      ], MicrophonePermission.values);
      expect(calls.first, isMethodCall('requestMicrophone', arguments: null));
    });

    for (final malformed in [
      null,
      {...closedState}..remove('selected'),
      {...closedState, 'selected': 'yes'},
      {...closedState, 'screenAccess': 'maybe'},
      {...closedState, 'microphone': true},
      {...closedState, 'open': null},
    ]) {
      test('should fail on the malformed state $malformed', () async {
        answer(() => malformed);

        await expectLater(assistant.state(), throwsA(AssistantFailure.failed));
      });
    }

    test('should send the place of the bubble and the chat title', () async {
      answer(() => null);

      await assistant.render(
        mood: AssistantMood.working,
        appearance: AppearanceMode.dark,
        coversNavigationBar: true,
        title: 'Trip',
        keepsBubble: true,
        seat: (centerX: 540, centerY: 900.5, diameter: 320),
        live: null,
        approval: null,
        sharing: null,
      );

      expect(calls, [
        isMethodCall(
          'render',
          arguments: {
            'mood': 'working',
            'appearance': 'dark',
            'coversNavigationBar': true,
            'title': 'Trip',
            'keepsBubble': true,
            'seat': {'centerX': 540.0, 'centerY': 900.5, 'diameter': 320.0},
            'live': null,
            'approval': null,
            'sharing': null,
          },
        ),
      ]);
    });

    test('should send null for a hidden bubble and a missing chat', () async {
      answer(() => null);

      await assistant.render(
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        coversNavigationBar: false,
        title: null,
        keepsBubble: false,
        seat: null,
        live: null,
        approval: null,
        sharing: null,
      );

      expect(calls, [
        isMethodCall(
          'render',
          arguments: {
            'mood': 'resting',
            'appearance': 'auto',
            'coversNavigationBar': false,
            'title': null,
            'keepsBubble': false,
            'seat': null,
            'live': null,
            'approval': null,
            'sharing': null,
          },
        ),
      ]);
    });

    test('should send what the bubble shows during a Live call', () async {
      answer(() => null);

      await assistant.render(
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        coversNavigationBar: false,
        title: null,
        keepsBubble: false,
        seat: null,
        live: (look: LiveLook.resultNext, isHermesWorking: false),
        approval: null,
        sharing: null,
      );

      expect(calls, [
        isMethodCall(
          'render',
          arguments: {
            'mood': 'resting',
            'appearance': 'auto',
            'coversNavigationBar': false,
            'title': null,
            'keepsBubble': false,
            'seat': null,
            'live': {'look': 'resultNext', 'isHermesWorking': false},
            'approval': null,
            'sharing': null,
          },
        ),
      ]);
    });

    for (final (method, ask) in [
      ('canShowBubble', () => assistant.canShowBubble()),
      ('requestBubble', () => assistant.requestBubble()),
    ]) {
      test('should read the answer of $method', () async {
        for (final isAllowed in [true, false]) {
          answer(() => isAllowed);
          expect(await ask(), isAllowed);
        }
        answer(() => 'granted');
        await expectLater(ask(), throwsA(AssistantFailure.failed));
      });
    }

    test('should send an approval in the words of the chat', () async {
      answer(() => null);

      await assistant.render(
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        coversNavigationBar: false,
        title: null,
        keepsBubble: false,
        seat: null,
        live: (look: LiveLook.listening, isHermesWorking: true),
        approval: (
          promptId: 'prompt-7',
          prompt: ChatApprovalPrompt(
            command: 'rm -rf /volume1/old',
            reason: ' recursive delete ',
            timeoutSeconds: 90,
            actions: const [
              ChatApprovalAction(
                label: 'Allow Once',
                choice: 'once',
                style: ChatPromptActionStyle.primary,
              ),
              ChatApprovalAction(
                label: 'Deny',
                choice: 'deny',
                style: ChatPromptActionStyle.danger,
              ),
            ],
          ),
          isSubmitting: true,
          error: 'Try again.',
        ),
        sharing: null,
      );

      expect((calls.single.arguments as Map<Object?, Object?>)['approval'], {
        'id': 'prompt-7',
        'question': 'Run this command?',
        'command': 'rm -rf /volume1/old',
        'reason': 'Why it was flagged: recursive delete',
        'deadline':
            "It won't run unless you answer within 1 minute 30 seconds.",
        'error': 'Try again.',
        'isSubmitting': true,
        'choices': [
          {
            'id': 'once',
            'label': 'Allow Once',
            'style': 'primary',
            'needsWholeCommand': true,
          },
          {
            'id': 'deny',
            'label': 'Deny',
            'style': 'danger',
            'needsWholeCommand': false,
          },
        ],
      });
    });

    for (final (sharing, sent) in [
      (
        const NotSharing(),
        {'state': 'off', 'problem': null, 'canRetry': false},
      ),
      (
        const AskingToShare(),
        {'state': 'asking', 'problem': null, 'canRetry': false},
      ),
      (
        const Sharing(obstacle: ScreenObstacle.blocked),
        {'state': 'on', 'problem': null, 'canRetry': false},
      ),
      (
        const NotSharing(problem: SharingProblem.unavailable),
        {
          'state': 'off',
          'problem': 'Couldn’t share. Try again',
          'canRetry': true,
        },
      ),
      (
        const NotSharing(problem: SharingProblem.usedUp),
        {
          'state': 'off',
          'problem': 'Your ChatGPT plan can’t read the screen now',
          'canRetry': false,
        },
      ),
    ]) {
      test('should show the screen as $sharing', () async {
        answer(() => null);

        await assistant.render(
          mood: AssistantMood.resting,
          appearance: AppearanceMode.auto,
          coversNavigationBar: false,
          title: null,
          keepsBubble: false,
          seat: null,
          live: (look: LiveLook.listening, isHermesWorking: false),
          approval: null,
          sharing: sharing,
        );

        final sentLook = calls.single.arguments as Map<Object?, Object?>;
        expect(sentLook['sharing'], sent);
      });
    }

    for (final (reported, from) in [
      (null, null),
      (
        {'centerX': 1030.0, 'centerY': 900.5, 'diameter': 157.5},
        (centerX: 1030.0, centerY: 900.5, diameter: 157.5),
      ),
    ]) {
      test('should start the opening of the sheet from $from', () async {
        answer(() => {'bubble': 3, 'from': reported});

        expect(await assistant.enter(), (bubble: 3, from: from));
        expect(calls, [isMethodCall('enter', arguments: null)]);
      });
    }

    test('should tell Android where the bubble is on its flight', () async {
      answer(() => null);

      await assistant.showFlight((
        centerX: 512.5,
        centerY: 1204.0,
        diameter: 151.5,
      ));

      expect(calls, [
        isMethodCall(
          'showFlight',
          arguments: {'centerX': 512.5, 'centerY': 1204.0, 'diameter': 151.5},
        ),
      ]);
    });

    test('should ask Android to close, dismiss and open the sheet and open '
        'the app', () async {
      answer(() => null);

      await assistant.close();
      await assistant.dismiss();
      await assistant.openSheet();
      await assistant.openApp();

      expect(calls, [
        isMethodCall('close', arguments: null),
        isMethodCall('dismiss', arguments: null),
        isMethodCall('openSheet', arguments: null),
        isMethodCall('openApp', arguments: null),
      ]);
    });

    for (final opened in [true, false]) {
      test('should say whether Android opened a link: '
          '$opened', () async {
        answer(() => opened);

        final result = await assistant.openLink(
          Uri.parse('https://example.com/tram?stop=28'),
        );

        expect(result, opened);
        expect(calls, [
          isMethodCall(
            'openLink',
            arguments: 'https://example.com/tram?stop=28',
          ),
        ]);
      });
    }

    for (final (code, failure) in [
      ('unavailable', AssistantFailure.unavailable),
      ('other', AssistantFailure.failed),
    ]) {
      test('should report $failure for the error code $code', () async {
        answer(() => throw PlatformException(code: code));

        await expectLater(assistant.openAssistantSettings(), throwsA(failure));
        await expectLater(assistant.close(), throwsA(failure));
      });
    }

    test('should be unavailable when Android has no assistant host', () async {
      await expectLater(
        assistant.state(),
        throwsA(AssistantFailure.unavailable),
      );
    });

    for (final app in ['Chrome', null]) {
      test('should return a picture of the app named $app', () async {
        answer(
          () => {
            'image': Uint8List.fromList([255, 216]),
            'app': app,
          },
        );

        final capture = await assistant.capture();

        expect(capture.image, [255, 216]);
        expect(capture.app, app);
      });
    }

    for (final (code, failure) in [
      ('closed', ScreenCaptureFailure.closed),
      ('denied', ScreenCaptureFailure.denied),
      ('blocked', ScreenCaptureFailure.blocked),
      ('failed', ScreenCaptureFailure.failed),
      ('other', ScreenCaptureFailure.failed),
    ]) {
      test('should report $failure for the capture error $code', () async {
        answer(() => throw PlatformException(code: code));

        await expectLater(assistant.capture(), throwsA(failure));
      });
    }

    for (final malformed in [
      null,
      {'image': Uint8List(0), 'app': 'Chrome'},
      {'image': 'jpeg', 'app': 'Chrome'},
      {
        'image': Uint8List.fromList([1]),
        'app': 7,
      },
    ]) {
      test('should fail on the malformed capture $malformed', () async {
        answer(() => malformed);

        await expectLater(
          assistant.capture(),
          throwsA(ScreenCaptureFailure.failed),
        );
      });
    }

    test('should fail a capture when Android has no assistant host', () async {
      await expectLater(
        assistant.capture(),
        throwsA(ScreenCaptureFailure.failed),
      );
    });

    test('should deliver sheet events in order', () async {
      await send('opened', opening(resume: true, chat: 'trip'));
      await send('closed');
      await send('dismissed');

      expect(events, const [
        AssistantOpened(resume: true, conversationId: 'trip'),
        AssistantClosed(),
        AssistantDismissed(),
      ]);
    });

    test('should deliver what the user did with the bubble', () async {
      await send('gesture', 'toggleMute');
      await send('gesture', 'openChat');
      await send('gesture', 'hangUp');
      await send('gesture', 'drop');

      expect(events, const [
        BubbleTouched(BubbleGesture.toggleMute),
        BubbleTouched(BubbleGesture.openChat),
        BubbleTouched(BubbleGesture.hangUp),
        BubbleTouched(BubbleGesture.drop),
      ]);
    });

    test('should deliver which choice was tapped for which approval', () async {
      await send('approval', {'id': 'prompt-7', 'choice': 'once'});

      expect(events, const [
        ApprovalAnswered(promptId: 'prompt-7', choice: 'once'),
      ]);
    });

    test('should deliver a tap that opens the Inbox', () async {
      await send('opened', opening(resume: true, chat: 'inbox'));

      expect(events, const [
        AssistantOpened(resume: true, conversationId: 'inbox'),
      ]);
    });

    test('should tell a gesture over another app from one in Apollo at '
        'once', () async {
      unawaited(send('opened', opening(resume: false)));
      unawaited(send('closed'));
      unawaited(send('opened', opening(resume: false, open: false)));

      expect(calls, isEmpty);
      expect(events, [
        const AssistantOpened(resume: false),
        isA<AssistantClosed>(),
        isA<AssistantRequestedInApp>(),
      ]);
    });

    test('should tell when the assistant starts over', () async {
      await send('opened', opening(resume: false, startsOver: true));

      expect(events, const [AssistantOpened(resume: false, startsOver: true)]);
    });

    test('should report a second gesture while the sheet is open', () async {
      await send('opened', opening(resume: false));
      await send('opened', opening(resume: false));

      expect(events, const [
        AssistantOpened(resume: false),
        AssistantOpened(resume: false),
      ]);
    });

    test('should ignore malformed and unknown calls', () async {
      await send('opened');
      await send('opened', {...opening(resume: true), 'resume': 'yes'});
      await send('closed', 1);
      await send('gesture', 'swipe');
      await send('gesture');
      await send('approval', {'id': 'prompt-7'});
      await send('unknown');

      expect(events, isEmpty);
    });

    test('should report an opening from before Dart started once', () async {
      answer(() => {...closedState, ...opening(resume: true, chat: 'trip')});

      await assistant.state();
      await assistant.state();

      expect(events, const [
        AssistantOpened(resume: true, conversationId: 'trip'),
      ]);
    });

    test('should not repeat an opening that Android already sent', () async {
      answer(() => {...closedState, ...opening(resume: false)});

      await send('opened', opening(resume: false));
      await assistant.state();

      expect(events, const [AssistantOpened(resume: false)]);
    });

    test('should report the next opening after the sheet closes', () async {
      answer(() => {...closedState, ...opening(resume: false)});
      await assistant.state();

      await send('closed');
      await assistant.state();

      expect(events, const [
        AssistantOpened(resume: false),
        AssistantClosed(),
        AssistantOpened(resume: false),
      ]);
    });

    test('should not report an opening when resume is absent', () async {
      answer(() => {...closedState, 'open': true, 'chat': null});

      await assistant.state();

      expect(events, isEmpty);
    });
  });
}
