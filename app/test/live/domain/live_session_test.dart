import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_live_chat.dart';
import 'fake_live_microphone.dart';
import 'fake_screen_reader.dart';
import 'fake_screen_share.dart';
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
  late FakeScreenShare screen;
  late FakeScreenReader reader;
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
    screen = FakeScreenShare();
    reader = FakeScreenReader();
    sent = [];
    stops = 0;
    untold = [];
    end = null;
    session = LiveSession(
      microphone: microphone,
      chat: chat,
      voice: voice,
      quietTime: const Duration(minutes: 2),
      judge: FakeTellingJudge(),
      phoneAccess: () => (canShowScreen: true, canControlPhone: false),
      startTimer: timers.start,
      onChanged: () {},
      onRequestSent: sent.add,
      onStopAsked: () => stops++,
      onTalk: (lines) => untold = lines,
      screen: (share: screen, reader: reader),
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
    test('should pass a request on with what the phone allows', () async {
      await talk();

      await hear(_table);

      expect(chat.handedOver, const [
        (
          requestId: 'table',
          text: 'Find a table for two.',
          access: (canShowScreen: true, canControlPhone: false),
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
        (event: CallReady(), isTellingNews: false, screen: null),
        (event: said, isTellingNews: false, screen: null),
        (event: told, isTellingNews: true, screen: null),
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

  group('Sharing the screen', () {
    Future<void> share() async {
      session.shareScreen();
      screen.emit(const ScreenShareStarted());
      await pumpEventQueue();
    }

    test('should pause while the chat covers the screen', () async {
      await talk();
      await share();

      session.setCovered(isCovered: true);
      screen.emit(ScreenPicture(Uint8List.fromList([1])));
      await pumpEventQueue();
      final whileCovered = [...reader.notes.keys];
      session.setCovered(isCovered: false);
      await pumpEventQueue();

      expect(session.sharing, const Sharing());
      expect(whileCovered, isEmpty);
      expect(reader.notes.keys, [1]);
    });

    test('should start and stop in the middle of a call', () async {
      await talk();

      await share();
      final shared = session.sharing;
      session.stopSharingScreen();

      expect(shared, const Sharing());
      expect((session.sharing, screen.isShared), (const NotSharing(), false));
      expect(voice.screenReports, const [
        ScreenShared(),
        ScreenNoLongerShared(),
      ]);
    });

    test('should reach the voice as soon as it can listen', () async {
      await run();
      await share();
      final early = [...voice.screenReports];

      await hear(const CallReady());

      expect(early, isEmpty);
      expect(voice.screenReports, const [ScreenShared()]);
    });

    test('should end when the call ends', () async {
      await talk();
      await share();

      await hangUp();
      session.shareScreen();

      expect((screen.isShared, screen.asks), (false, 1));
      expect(session.sharing, const NotSharing());
    });

    test('should go on while muted', () async {
      await talk();
      await share();

      session.toggleMute();
      await pumpEventQueue();

      expect((voice.isMuted, session.sharing), (true, const Sharing()));
    });

    test('should stay on the line while the screen changes', () async {
      await talk();
      await share();
      timers.elapse(const Duration(seconds: 90));
      screen.emit(const ScreenChanged());
      await pumpEventQueue();

      timers.elapse(const Duration(seconds: 90));
      await pumpEventQueue();

      expect(end, isNull);
    });

    test('should hang up when nobody talks and nothing changes', () async {
      await talk();
      await share();

      timers.elapse(const Duration(minutes: 2));
      await pumpEventQueue();

      expect(end, const WentQuiet());
    });

    test('should end when the voice says so', () async {
      await talk();
      await share();

      await hermes(const [ScreenLeft()]);

      expect(session.sharing, const NotSharing());
    });

    test('should answer what is handed over', () async {
      await talk();
      await share();
      screen.onLook = () async => ScreenPicture(Uint8List(1));
      reader.reply = () async => 'It is a menu.';

      await hear(_table);
      final answer = await chat.lookFirst(_table.text, needsScreen: false);

      expect(answer, const SeenOnScreen('It is a menu.'));
    });

    test('should tell the answer before the next note', () async {
      final sending = Completer<String?>();
      chat.send = (_) => sending.future;
      screen.onLook = () async => ScreenPicture(Uint8List(1));
      reader.reply = () async => 'Canto da Vila has a table for two.';
      await talk();
      await share();
      await hear(_table);
      screen.emit(ScreenPicture(Uint8List.fromList([1])));
      await pumpEventQueue();
      reader.notes[1]!.complete('A list of restaurants.');
      await chat.lookFirst(_table.text, needsScreen: false);
      sending.complete(null);
      await pumpEventQueue();
      await hermes(const [NewsArrived(_tableFound), RequestFinished('table')]);
      timers.elapse(const Duration(seconds: 5));
      await pumpEventQueue();
      final reportsBefore = [...voice.screenReports];

      await hear(
        const VoiceSaid(
          turnId: 'answer',
          text: 'Canto da Vila has a table for two.',
          turn: VoiceTurn.finished,
        ),
      );

      expect(voice.tellings.single.text, _tableFound.text);
      expect(reportsBefore, const [ScreenShared()]);
      expect(
        voice.screenReports.last,
        const ScreenDescribed('A list of restaurants.'),
      );
    });

    test('should not hold back a note while Hermes works', () async {
      final sending = Completer<String?>();
      chat.send = (_) => sending.future;
      screen.onLook = () async => ScreenPicture(Uint8List(1));
      await talk();
      await share();
      await hear(_table);
      screen.emit(ScreenPicture(Uint8List.fromList([1])));
      await pumpEventQueue();
      reader.notes[1]!.complete('A map.');
      await pumpEventQueue();
      final before = [...voice.screenReports];

      await chat.lookFirst(_table.text, needsScreen: false);

      expect(before, const [ScreenShared()]);
      expect(voice.screenReports.last, const ScreenDescribed('A map.'));
    });

    test('should not hold back a note when nothing was looked up', () async {
      chat.send = (_) async => null;
      await talk();
      await share();
      await hear(_table);

      screen.emit(ScreenPicture(Uint8List.fromList([1])));
      await pumpEventQueue();
      reader.notes[1]!.complete('A map.');
      await pumpEventQueue();

      expect(voice.screenReports.last, const ScreenDescribed('A map.'));
    });

    for (final (place, wait) in const [
      ('waiting', Duration.zero),
      ('being told', Duration(seconds: 5)),
    ]) {
      test('should get its note once news $place is withdrawn', () async {
        await talk();
        await share();
        await hermes(const [NewsArrived(_tableFound)]);
        timers.elapse(wait);
        screen.emit(ScreenPicture(Uint8List.fromList([1])));
        await pumpEventQueue();
        reader.notes[1]!.complete('A map.');
        await pumpEventQueue();
        final before = [...voice.screenReports];

        await hermes([NewsWithdrawn(_tableFound.id)]);

        expect(before, const [ScreenShared()]);
        expect(voice.screenReports.last, const ScreenDescribed('A map.'));
      });
    }

    test('should start for a question the voice needs it for', () async {
      await talk();

      await hermes(const [ScreenNeeded('What is this?')]);

      expect(session.sharing, const NotSharing());
      expect(chat.handedOver.single.text, 'What is this?');
      unawaited(chat.lookFirst('What is this?', needsScreen: true));
      expect(session.sharing, const AskingToShare());
    });

    test('should circle the bubble until that question is settled', () async {
      await talk();
      await hermes(const [ScreenNeeded('What is this?')]);
      final before = session.state.bubble;

      await hermes(const [RequestFinished('question-1')]);

      expect(before, (
        look: LiveLook.listening,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: true,
      ));
      expect(session.state.bubble, (
        look: LiveLook.listening,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test('should not leave the user without an answer after a no', () async {
      await talk();
      await hermes(const [ScreenNeeded('What is this?')]);
      final answer = chat.lookFirst('What is this?', needsScreen: true);

      screen.emit(const ScreenShareRefused(ScreenShareRefusal.declined));
      final outcome = await answer;
      timers.elapse(const Duration(seconds: 5));
      await pumpEventQueue();

      expect(outcome, const NotShown());
      expect(voice.tellings.single.request, 'What is this?');
    });

    test('should let the chat know what the voice knows of it', () async {
      reader.reply = () async => 'At 14:31.';
      await talk();
      await share();
      screen.emit(ScreenPicture(Uint8List.fromList([1])));
      await pumpEventQueue();
      reader.notes[1]!.complete('A timetable.');
      await pumpEventQueue();

      await hear(const VoiceStoppedSpeaking());

      expect(chat.heard.last.screen, (note: 'A timetable.'));
    });

    test('should rest during a phone call', () async {
      await talk();
      await share();
      await android(const LiveMicrophoneInterrupted());
      screen.emit(ScreenPicture(Uint8List.fromList([1])));
      await pumpEventQueue();
      final looksMeanwhile = [...reader.notes.keys];

      await android(const LiveMicrophoneResumed());

      expect(looksMeanwhile, isEmpty);
      expect(reader.notes.keys, [1]);
    });

    test('should start for a question that is already with Hermes', () async {
      await talk();

      await hermes(const [ScreenNeeded(null)]);

      expect(session.sharing, const AskingToShare());
      expect(chat.handedOver, isEmpty);
    });

    test('should have the voice say why it cannot go on', () async {
      await talk();
      session.shareScreen();

      screen.emit(const ScreenShareRefused(ScreenShareRefusal.unavailable));
      await pumpEventQueue();
      timers.elapse(const Duration(seconds: 5));
      await pumpEventQueue();

      expect(
        session.sharing,
        const NotSharing(problem: SharingProblem.unavailable),
      );
      expect(voice.tellings.single.kind, NewsKind.failure);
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
