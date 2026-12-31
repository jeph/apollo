import 'dart:async';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_live_chat.dart';
import 'fake_live_microphone.dart';
import 'fake_telling_judge.dart';
import 'fake_timers.dart';
import 'fake_voice_call.dart';

const _table = RequestHandedOver(id: 'table', text: 'Find a table for two.');
const _tableFound = News(
  id: 'reply-1',
  kind: NewsKind.result,
  text: 'Canto da Vila has a table for two.',
  request: 'Find a table for two.',
);

void main() {
  late FakeLiveMicrophone microphone;
  late FakeLiveChat chat;
  late FakeVoiceCall voice;
  late FakeTimers timers;
  late LiveSession session;
  late List<String> sent;
  late int stops;
  late List<SpokenLine> untold;
  CallEnd? end;

  setUp(() {
    microphone = FakeLiveMicrophone();
    chat = FakeLiveChat();
    voice = FakeVoiceCall();
    timers = FakeTimers();
    sent = [];
    stops = 0;
    untold = [];
    end = null;
    session = LiveSession(
      microphone: microphone,
      chat: chat,
      voice: voice,
      quietTime: const Duration(minutes: 2),
      listensThroughout: false,
      judge: FakeTellingJudge(),
      deviceAccess: () => (canShowScreen: true, canControlAndroid: false),
      startTimer: timers.start,
      onChanged: () {},
      onRequestSent: sent.add,
      onStopAsked: () => stops++,
      onTalk: (lines) => untold = lines,
    );
  });

  Future<void> run() async {
    unawaited(session.run().then((reason) => end = reason));
    await pumpEventQueue();
  }

  Future<void> hear(VoiceEvent event) async {
    voice.emit(event);
    await pumpEventQueue();
  }

  Future<void> hermes(List<LiveChatEvent> events) async {
    events.forEach(chat.emit);
    await pumpEventQueue();
  }

  Future<void> android(LiveMicrophoneEvent event) async {
    microphone.emit(event);
    await pumpEventQueue();
  }

  Future<void> talk() async {
    await run();
    await hear(const CallReady());
  }

  Future<void> hangUp() async {
    session.hangUp();
    await pumpEventQueue();
  }

  group('Starting', () {
    test('should not open the call before it has the microphone', () async {
      microphone.answer = null;
      await run();
      final startedEarly = voice.isStarted;

      await android(const LiveMicrophoneStarted());

      expect((startedEarly, voice.isStarted), (false, true));
    });

    test('should end with the reason when the microphone is refused', () async {
      microphone.answer = const LiveMicrophoneRefused(
        LiveMicrophoneRefusal.inUse,
      );

      await run();

      expect(end, const MicrophoneRefused(LiveMicrophoneRefusal.inUse));
      expect(voice.isStarted, isFalse);
      expect(chat.isClosed, isTrue);
    });

    test('should leave the microphone alone when already hung up', () async {
      await hangUp();

      await run();

      expect((end, microphone.holds), (const HungUp(), 0));
    });
  });

  group('Handing over', () {
    test('should pass a request on with what the device allows', () async {
      await talk();

      await hear(_table);

      expect(chat.handedOver, const [
        (
          requestId: 'table',
          text: 'Find a table for two.',
          access: (canShowScreen: true, canControlAndroid: false),
        ),
      ]);
      expect(sent, ['message-table']);
    });

    test('should tell the result once Hermes has it', () async {
      await talk();
      await hear(_table);
      final whileWorking = session.state.bubble;

      await hermes(const [NewsArrived(_tableFound), RequestFinished('table')]);
      final whenFinished = session.state.bubble;
      timers.elapse(const Duration(seconds: 1));

      expect(whileWorking, (
        look: LiveLook.listening,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: true,
      ));
      expect(whenFinished, (
        look: LiveLook.resultNext,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
      expect(voice.tellings, const [
        Telling(
          kind: NewsKind.result,
          text: 'Canto da Vila has a table for two.',
          request: 'Find a table for two.',
        ),
      ]);
    });

    test('should say so when a request cannot be passed on', () async {
      chat.send = (_) => throw const FormatException('Too long');
      await talk();

      await hear(_table);
      timers.elapse(const Duration(seconds: 1));

      expect(voice.tellings.single.kind, NewsKind.failure);
      expect(session.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should let the chat hear everything that is said', () async {
      const said = UserSaid(turnId: 'a', text: 'Hello.', isFinal: true);
      const told = VoiceSaid(
        turnId: 'b',
        text: 'Canto da Vila has a table for two.',
        turn: VoiceTurn.finished,
      );
      await talk();
      await hear(said);
      await hermes(const [NewsArrived(_tableFound)]);
      timers.elapse(const Duration(seconds: 2));

      await hear(told);

      expect(chat.heard, const [
        (event: CallReady(), isTellingNews: false),
        (event: said, isTellingNews: false),
        (event: told, isTellingNews: true),
      ]);
    });

    test('should mark told news as read in the chat', () async {
      await talk();
      await hermes(const [NewsArrived(_tableFound)]);
      timers.elapse(const Duration(seconds: 1));

      await hear(
        const VoiceSaid(
          turnId: 'b',
          text: 'Canto da Vila has a table for two.',
          turn: VoiceTurn.finished,
        ),
      );

      expect(chat.reports, const [
        (newsId: 'reply-1', outcome: NewsOutcome.told),
      ]);
    });

    test('should let the voice know about progress', () async {
      await talk();

      await hermes(const [ProgressNoted('Reading the menu')]);

      expect(voice.notes, ['Reading the menu']);
    });
  });

  test('should say at once that the user wants Hermes to stop', () async {
    await talk();

    await hermes([const StopAsked()]);

    expect(stops, 1);
  });

  group('A message typed in the chat', () {
    test('should be known to the voice, which waits for the result', () async {
      await talk();

      await hermes(const [RequestTyped(messageId: 'm1', text: 'For five')]);
      final whileWorking = session.state;
      await hermes(const [RequestFinished('m1')]);

      expect(voice.typedNotes, ['For five']);
      expect(whileWorking.bubble.isHermesWorking, isTrue);
      expect(session.state.bubble.isHermesWorking, isFalse);
    });

    test('should have its result told to a muted user', () async {
      await talk();
      session.toggleMute();
      await pumpEventQueue();

      await hermes(const [
        RequestTyped(messageId: 'm1', text: 'For five'),
        NewsArrived(_tableFound),
        RequestFinished('m1'),
      ]);
      timers.elapse(const Duration(seconds: 5));
      await pumpEventQueue();

      expect(voice.tellings, hasLength(1));
    });
  });

  test('should pass on what the chat has yet to get', () async {
    const said = [(isUser: true, isRequest: false, text: 'Hi')];
    await talk();

    await hermes(const [TalkChanged(said)]);

    expect(untold, said);
  });

  group('Muting', () {
    test('should mute and unmute', () async {
      await talk();

      session.toggleMute();
      final afterOneTap = voice.isMuted;
      session.toggleMute();

      expect((afterOneTap, voice.isMuted), (true, false));
    });

    test('should start muted when tapped before there is a call', () async {
      microphone.answer = null;
      await run();
      session.toggleMute();
      final before = session.state.bubble.isMuted;

      await android(const LiveMicrophoneStarted());
      await hear(const CallReady());

      expect(before, isTrue);
      expect(session.state.bubble.isMuted, isTrue);
      expect(voice.isMuted, isTrue);
    });

    test('should go on by itself after a phone call', () async {
      await talk();

      await android(const LiveMicrophoneInterrupted());
      final during = (voice.isMuted, voice.isAudible);
      await android(const LiveMicrophoneResumed());

      expect(during, (true, false));
      expect((voice.isMuted, voice.isAudible), (false, true));
    });

    test('should stay muted after a phone call when it was before', () async {
      await talk();
      session.toggleMute();

      await android(const LiveMicrophoneInterrupted());
      await android(const LiveMicrophoneResumed());

      expect((voice.isMuted, voice.isAudible), (true, true));
    });

    test('should take the sound back from a video with a tap', () async {
      await talk();
      await android(const LiveMicrophoneInterrupted());

      session.toggleMute();
      await android(const LiveMicrophoneResumed());

      expect(microphone.resumes, 1);
      expect((voice.isMuted, voice.isAudible), (false, true));
    });

    test('should hang up rather than listen on when muting fails', () async {
      await talk();
      voice.brokenMute = Exception('no recorder');

      session.toggleMute();
      await pumpEventQueue();

      expect(end, const HungUp());
    });
  });

  group('Approvals', () {
    final approval = (
      promptId: 'prompt-1',
      prompt: ChatApprovalPrompt(command: 'rm old', actions: const []),
      isSubmitting: false,
      error: null,
    );

    test('should pass on the choice for the approval that waits', () async {
      await talk();
      await hermes([ApprovalChanged(approval)]);

      session.answerApproval('prompt-1', 'once');

      expect(session.approval, approval);
      expect(chat.approvals, [(promptId: 'prompt-1', choice: 'once')]);
    });

    test('should show no approval once the call is over', () async {
      await talk();
      await hermes([ApprovalChanged(approval)]);

      await hangUp();

      expect(session.approval, isNull);
    });
  });

  group('Ending', () {
    test('should free the microphone before it is over', () async {
      final callOver = Completer<void>();
      final released = Completer<void>();
      voice.freeMicrophone = () => callOver.future;
      microphone.release = () => released.future;
      await talk();

      await hangUp();
      final whileHangingUp = (microphone.isHeld, end);
      callOver.complete();
      await pumpEventQueue();
      final whileReleasing = end;
      released.complete();
      await pumpEventQueue();

      expect(whileHangingUp, (true, null));
      expect(whileReleasing, isNull);
      expect((microphone.isHeld, end), (false, const HungUp()));
    });

    test('should be over even when nothing answers anymore', () async {
      voice.freeMicrophone = () => Completer<void>().future;
      microphone.release = () => Completer<void>().future;
      await talk();
      await hangUp();

      for (var step = 0; step < 4; step++) {
        timers.elapse(longestEndingStep);
        await pumpEventQueue();
      }

      expect(end, const HungUp());
    });

    test('should be over even when hanging up fails', () async {
      voice.freeMicrophone = () async => throw Exception('no line');
      microphone.release = () async => throw Exception('no service');
      await talk();

      await hangUp();

      expect(end, const HungUp());
      expect(chat.isClosed, isTrue);
    });

    test('should hang up from the notification', () async {
      await talk();

      await android(const LiveHangUpRequested());

      expect(end, const HungUp());
    });

    test('should report what was never told before it closes', () async {
      await talk();
      await hear(const UserStartedSpeaking());
      await hermes(const [NewsArrived(_tableFound)]);

      await hangUp();

      expect(chat.reports, const [
        (newsId: 'reply-1', outcome: NewsOutcome.leftUnread),
      ]);
      expect(chat.isClosed, isTrue);
    });

    for (final reason in <CallEnd>[
      const ConnectionLost(),
      const NotSignedIn(),
      const TimeLimitReached(),
      UsedUp(resetsAt: DateTime.utc(2026)),
    ]) {
      test('should end with ${reason.runtimeType}', () async {
        await talk();

        await hear(CallEnded(reason));

        expect(end, reason);
        expect(microphone.isHeld, isFalse);
      });
    }
  });
}
