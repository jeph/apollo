import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/data/android_assistant.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/android_control_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidAssistant', () {
    const channel = MethodChannel('apollo/assistant');
    const closedState = {
      'selected': true,
      'screenAccess': 'granted',
      'microphone': 'needed',
    };
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late AndroidAssistant assistant;
    late FakeAndroidControl control;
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
      bool isInApp = false,
      String? chat,
    }) => {
      'resume': resume,
      'startsOver': startsOver,
      'isInApp': isInApp,
      'chat': chat,
    };

    setUp(() {
      calls = [];
      events = [];
      control = FakeAndroidControl();
      assistant = AndroidAssistant(channel, control: control);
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
        ));
        expect(calls, [isMethodCall(method, arguments: null)]);
      });
    }

    test('should open the accessibility settings for Pilot', () async {
      await assistant.openControlSettings();
      expect(control.accessibilityOpenings, 1);

      control.failure = const AndroidControlFailure(AndroidControlError.failed);
      await expectLater(
        assistant.openControlSettings(),
        throwsA(AssistantFailure.failed),
      );
    });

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
    ]) {
      test('should fail on the malformed state $malformed', () async {
        answer(() => malformed);

        await expectLater(assistant.state(), throwsA(AssistantFailure.failed));
      });
    }

    test('should send the place of the bubble and the chat title', () async {
      answer(() => null);

      await assistant.render((
        mood: AssistantMood.working,
        appearance: AppearanceMode.dark,
        reachesBottomEdge: true,
        title: 'Trip',
        keepsBubble: true,
        seat: (centerX: 540, centerY: 900.5, diameter: 320),
        live: null,
        isChatOn: false,
        approval: null,
      ));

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
            'isChatOn': false,
            'approval': null,
          },
        ),
      ]);
    });

    test('should send what the bubble shows during a Live call', () async {
      answer(() => null);

      await assistant.render((
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        reachesBottomEdge: false,
        title: null,
        keepsBubble: false,
        seat: null,
        live: (
          look: LiveLook.resultNext,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: false,
        ),
        isChatOn: false,
        approval: null,
      ));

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
            'live': {
              'look': 'resultNext',
              'isMuted': false,
              'isOnHold': false,
              'isHermesWorking': false,
              'description': 'Live, has a result',
            },
            'side': {
              'buttons': [
                {'gesture': 'toggleChat', 'label': 'Chat', 'isOn': false},
                {'gesture': 'toggleMute', 'label': 'Mute', 'isOn': false},
                {'gesture': 'hangUp', 'label': 'Hang up', 'isOn': false},
              ],
              'tap': 'Show or hide buttons',
              'drop': 'Hang up and remove bubble',
            },
            'isChatOn': false,
            'approval': null,
          },
        ),
      ]);
    });

    group('the buttons of a Live call', () {
      AssistantFrame frame(BubbleLook? live) => (
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        reachesBottomEdge: false,
        title: null,
        keepsBubble: false,
        seat: null,
        live: live,
        isChatOn: false,
        approval: null,
      );
      BubbleLook look(LiveLook look, {bool isMuted = false}) => (
        look: look,
        isMuted: isMuted,
        isOnHold: false,
        isHermesWorking: false,
      );
      List<bool> sent() => [
        for (final call in calls) (call.arguments as Map).containsKey('side'),
      ];

      test('should only be sent when they change or a call begins', () async {
        answer(() => null);

        for (final live in [
          look(LiveLook.listening),
          look(LiveLook.talking),
          look(LiveLook.talking, isMuted: true),
          look(LiveLook.resting, isMuted: true),
          null,
          look(LiveLook.resting, isMuted: true),
        ]) {
          await assistant.render(frame(live));
        }

        expect(sent(), [true, false, true, false, false, true]);
      });

      test('should be sent again after Android refused a look', () async {
        var fails = true;
        answer(() => fails ? throw PlatformException(code: 'error') : null);
        await expectLater(
          assistant.render(frame(look(LiveLook.listening))),
          throwsA(AssistantFailure.failed),
        );

        fails = false;
        await assistant.render(frame(look(LiveLook.listening)));

        expect(sent(), [true, true]);
      });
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

      await assistant.render((
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        reachesBottomEdge: false,
        title: null,
        keepsBubble: false,
        seat: null,
        live: (
          look: LiveLook.listening,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: true,
        ),
        isChatOn: false,
        approval: (
          promptId: 'prompt-7',
          prompt: ChatApprovalPrompt(
            command: 'rm -rf /volume1/old',
            reason: ' recursive delete ',
            timeoutSeconds: 90,
            actions: const [
              ChatPromptAction(
                label: 'Allow Once',
                choice: 'once',
                style: ChatPromptActionStyle.primary,
              ),
              ChatPromptAction(
                label: 'Deny',
                choice: 'deny',
                style: ChatPromptActionStyle.danger,
              ),
            ],
          ),
          isSubmitting: true,
          error: 'Try again.',
        ),
      ));

      expect((calls.single.arguments as Map<Object?, Object?>)['approval'], {
        'id': 'prompt-7',
        'question': 'Run this command?',
        'command': 'rm -rf /volume1/old',
        'reason': 'Why it was flagged: recursive delete',
        'deadline':
            "It won't run unless you answer within 1 minute 30 seconds.",
        'error': 'Try again.',
        'isSubmitting': true,
        'tooLong':
            'Not everything fits here. '
            'Open the chat to read all of it and answer.',
        'openChat': 'Open chat',
        'lines': [
          [
            {
              'id': 'once',
              'label': 'Allow Once',
              'style': 'primary',
              'needsWholeCommand': true,
            },
          ],
          [
            {
              'id': 'deny',
              'label': 'Deny',
              'style': 'danger',
              'needsWholeCommand': false,
            },
          ],
        ],
      });
    });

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
      ), isLanded: false);

      expect(calls, [
        isMethodCall(
          'showFlight',
          arguments: {'centerX': 512.5, 'centerY': 1204.0, 'diameter': 151.5},
        ),
      ]);
    });

    test('should tell Android that the bubble was touched', () async {
      answer(() => null);

      await assistant.touchBubble();

      expect(calls, [isMethodCall('touchBubble', arguments: null)]);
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

    test('should fail when Android reports an error', () async {
      answer(() => throw PlatformException(code: 'unavailable'));

      await expectLater(
        assistant.openAssistantSettings(),
        throwsA(AssistantFailure.failed),
      );
      await expectLater(assistant.close(), throwsA(AssistantFailure.failed));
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

    test('should deliver where the bubble is when the sheet closes', () async {
      await send('leaving', {
        'centerX': 819.0,
        'centerY': 1110.5,
        'diameter': 136.5,
      });

      expect(events, const [
        AssistantLeaving((centerX: 819, centerY: 1110.5, diameter: 136.5)),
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
      unawaited(send('opened', opening(resume: false, isInApp: true)));

      expect(calls, isEmpty);
      expect(events, [
        const AssistantOpened(resume: false),
        isA<AssistantClosed>(),
        const AssistantOpened(resume: false, isInApp: true),
      ]);
    });

    test(
      'should tell of a dismissal nobody heard before the opening',
      () async {
        answer(
          () => {
            ...closedState,
            'dismissed': true,
            ...opening(resume: false, startsOver: true),
          },
        );

        await assistant.state();

        expect(events, const [
          AssistantDismissed(),
          AssistantOpened(resume: false, startsOver: true),
        ]);
      },
    );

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

    test('should report an opening from before Dart started', () async {
      answer(() => {...closedState, ...opening(resume: true, chat: 'trip')});

      await assistant.state();

      expect(events, const [
        AssistantOpened(resume: true, conversationId: 'trip'),
      ]);
    });

    test('should not report an opening when Android has none', () async {
      answer(() => closedState);

      await assistant.state();

      expect(events, isEmpty);
    });
  });
}
