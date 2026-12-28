import 'dart:async';

import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_timers.dart';
import 'fake_voice_call.dart';

const _table = RequestHandedOver(id: 'table', text: 'Find a table for two.');
const _tram = RequestHandedOver(id: 'tram', text: 'When is the last tram?');

void main() {
  late FakeVoiceCall voice;
  late FakeTimers timers;
  late LiveCall call;

  setUp(() {
    voice = FakeVoiceCall();
    timers = FakeTimers();
    call = LiveCall(
      voice: voice,
      quietTime: const Duration(minutes: 2),
      startTimer: timers.start,
    );
  });

  void startAndGetReady() {
    call.start();
    voice.emit(const CallReady());
  }

  group('Starting', () {
    test('should be idle until it starts', () {
      expect(call.state, const LiveIdle());
      expect(voice.isStarted, isFalse);
    });

    test('should be starting until the call is ready', () {
      call.start();

      expect(voice.isStarted, isTrue);
      expect(call.state, const LiveOngoing());
    });

    test('should listen once the call is ready', () {
      call.start();

      voice.emit(const CallReady());

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should connect silently before the microphone is open', () async {
      call.start(isMicrophoneOpen: false);
      voice.emit(const CallReady());

      expect((voice.isStarted, voice.isMuted), (true, true));
      expect(call.state, const LiveOngoing());
    });

    test('should listen once the microphone is open as well', () async {
      final events = call.events.toList();
      call.start(isMicrophoneOpen: false);
      voice.emit(const CallReady());

      await call.microphoneOpened();

      expect(voice.isMuted, isFalse);
      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
      await call.hangUp();
      expect(await events, const [CallReady()]);
    });

    test('should wait for the call when the microphone opens first', () async {
      call.start(isMicrophoneOpen: false);
      await call.microphoneOpened();
      final beforeReady = call.state;

      voice.emit(const CallReady());

      expect(beforeReady, const LiveOngoing());
      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should stay muted when the user muted it meanwhile', () async {
      call.start(isMicrophoneOpen: false);
      await call.setMuted(muted: true);

      await call.microphoneOpened();

      expect(voice.isMuted, isTrue);
    });

    test('should not hear the user when unmuted before it opens', () async {
      await call.setMuted(muted: true);
      call.start(isMicrophoneOpen: false);

      await call.setMuted(muted: false);
      final beforeItOpens = voice.isMuted;
      await call.microphoneOpened();

      expect((beforeItOpens, voice.isMuted), (true, false));
    });

    test('should keep the running call when started again', () {
      startAndGetReady();

      call.start();

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should end with the reason when the call cannot start', () {
      final usedUp = UsedUp(resetsAt: DateTime.utc(2026, 12, 25, 8));
      call.start();

      voice.emit(CallEnded(usedUp));

      expect(call.state, LiveEnded(usedUp));
    });

    test('should end when hung up while starting', () async {
      call.start();

      await call.hangUp();
      voice.emit(const CallReady());

      expect(call.state, const LiveEnded(HungUp()));
      expect(voice.hangUps, 1);
    });

    test('should never start once it was hung up', () async {
      await call.hangUp();

      call.start();

      expect(call.state, const LiveEnded(HungUp()));
      expect(voice.isStarted, isFalse);
      expect(voice.hangUps, 0);
    });

    test('should stay muted when muted while starting', () async {
      call.start();

      await call.setMuted(muted: true);
      voice.emit(const CallReady());

      expect(voice.isMuted, isTrue);
      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, isMuted: true),
      );
    });
  });

  group('Talking and listening', () {
    test('should talk while the voice speaks', () {
      startAndGetReady();

      voice.emit(const VoiceStartedSpeaking());

      expect(call.state, const LiveOngoing(phase: LivePhase.talking));
    });

    test('should listen again when the voice stops', () {
      startAndGetReady();

      voice
        ..emit(const VoiceStartedSpeaking())
        ..emit(const VoiceStoppedSpeaking());

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should keep talking while the user speaks at the same time', () {
      startAndGetReady();

      voice
        ..emit(const UserStartedSpeaking())
        ..emit(const VoiceStartedSpeaking());

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.talking, isUserSpeaking: true),
      );
    });

    test('should keep talking when the user stops', () {
      startAndGetReady();

      voice
        ..emit(const UserStartedSpeaking())
        ..emit(const VoiceStartedSpeaking())
        ..emit(const UserStoppedSpeaking());

      expect(call.state, const LiveOngoing(phase: LivePhase.talking));
    });

    test('should keep talking when ready is reported again', () {
      startAndGetReady();

      voice
        ..emit(const VoiceStartedSpeaking())
        ..emit(const CallReady());

      expect(call.state, const LiveOngoing(phase: LivePhase.talking));
    });

    test('should listen after one stop when a start was reported twice', () {
      startAndGetReady();

      voice
        ..emit(const VoiceStartedSpeaking())
        ..emit(const VoiceStartedSpeaking())
        ..emit(const VoiceStoppedSpeaking());

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should still be starting when a stop comes before ready', () {
      call.start();

      voice.emit(const VoiceStoppedSpeaking());

      expect(call.state, const LiveOngoing());
    });
  });

  group('Muting', () {
    test('should let the voice talk and Hermes work while muted', () async {
      startAndGetReady();
      await call.setMuted(muted: true);

      voice
        ..emit(_table)
        ..emit(const VoiceStartedSpeaking());
      call.setResultNext(isNext: true);

      expect(
        call.state,
        const LiveOngoing(
          phase: LivePhase.talking,
          isMuted: true,
          openRequests: 1,
          isResultNext: true,
        ),
      );
    });

    test('should turn the microphone back on when unmuted', () async {
      startAndGetReady();
      await call.setMuted(muted: true);

      await call.setMuted(muted: false);

      expect(voice.isMuted, isFalse);
      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });
  });

  group('On hold', () {
    test('should neither hear nor be heard', () async {
      startAndGetReady();

      await call.setOnHold(onHold: true);

      expect((voice.isMuted, voice.isAudible), (true, false));
      expect(call.state.bubble.isOnHold, isTrue);
    });

    test('should go on afterwards', () async {
      startAndGetReady();
      await call.setOnHold(onHold: true);

      await call.setOnHold(onHold: false);

      expect((voice.isMuted, voice.isAudible), (false, true));
      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should stay muted afterwards when the user had muted', () async {
      startAndGetReady();
      await call.setMuted(muted: true);
      await call.setOnHold(onHold: true);

      await call.setOnHold(onHold: false);

      expect((voice.isMuted, voice.isAudible), (true, true));
      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, isMuted: true),
      );
    });

    test('should stay silent when the user unmutes meanwhile', () async {
      startAndGetReady();
      await call.setMuted(muted: true);
      await call.setOnHold(onHold: true);

      await call.setMuted(muted: false);

      expect((voice.isMuted, voice.isAudible), (true, false));
    });
  });

  test('should stay on hold when the voice may be heard again', () async {
    startAndGetReady();
    await call.setSilenced(silenced: true);
    await call.setOnHold(onHold: true);

    await call.setSilenced(silenced: false);

    expect(voice.isAudible, isFalse);
  });

  group('Hermes working', () {
    test('should work on a request handed over while the voice talks', () {
      startAndGetReady();

      voice
        ..emit(const VoiceStartedSpeaking())
        ..emit(_table);

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.talking, openRequests: 1),
      );
    });

    test('should keep working when the second request finishes first', () {
      startAndGetReady();
      voice
        ..emit(_table)
        ..emit(_tram);

      call.requestFinished('tram');

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, openRequests: 1),
      );
    });

    test('should stop working once every request has finished', () {
      startAndGetReady();
      voice
        ..emit(_table)
        ..emit(_tram);

      call
        ..requestFinished('tram')
        ..requestFinished('table');

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should count a request once when it is handed over twice', () {
      startAndGetReady();

      voice
        ..emit(_table)
        ..emit(_table);

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, openRequests: 1),
      );
    });

    test('should not reopen a finished request that is handed over again', () {
      startAndGetReady();
      voice.emit(_table);
      call.requestFinished('table');

      voice.emit(_table);

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should keep the other request open when one finishes twice', () {
      startAndGetReady();
      voice
        ..emit(_table)
        ..emit(_tram);

      call
        ..requestFinished('tram')
        ..requestFinished('tram');

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, openRequests: 1),
      );
    });

    test('should have a result next while another request is open', () {
      startAndGetReady();
      voice
        ..emit(_table)
        ..emit(_tram);

      call
        ..setResultNext(isNext: true)
        ..requestFinished('table');

      expect(
        call.state,
        const LiveOngoing(
          phase: LivePhase.listening,
          openRequests: 1,
          isResultNext: true,
        ),
      );
    });

    test('should drop in a result once the voice stops talking', () {
      startAndGetReady();
      voice
        ..emit(_table)
        ..emit(const VoiceStartedSpeaking());

      call
        ..setResultNext(isNext: true)
        ..requestFinished('table');
      expect(call.state.bubble, (
        look: LiveLook.talking,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: true,
      ));

      voice.emit(const VoiceStoppedSpeaking());
      expect(call.state.bubble, (
        look: LiveLook.resultNext,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test('should drop in a result once the user unmutes', () async {
      startAndGetReady();
      voice.emit(_table);
      await call.setMuted(muted: true);

      call
        ..setResultNext(isNext: true)
        ..requestFinished('table');
      expect(call.state.bubble, (
        look: LiveLook.resting,
        isMuted: true,
        isOnHold: false,
        isHermesWorking: true,
      ));

      await call.setMuted(muted: false);
      expect(call.state.bubble, (
        look: LiveLook.resultNext,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test('should have nothing next once the result is settled', () {
      startAndGetReady();

      call
        ..setResultNext(isNext: true)
        ..setResultNext(isNext: false);

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });
  });

  group('Ending', () {
    test('should end with the reason when the call drops', () {
      startAndGetReady();

      voice
        ..emit(const VoiceStartedSpeaking())
        ..emit(const CallEnded(ConnectionLost()));

      expect(call.state, const LiveEnded(ConnectionLost()));
    });

    test('should ignore everything after the end', () async {
      startAndGetReady();
      voice
        ..emit(_table)
        ..emit(const CallEnded(TimeLimitReached()))
        ..emit(const CallReady())
        ..emit(const VoiceStartedSpeaking())
        ..emit(_tram)
        ..emit(const CallEnded(ConnectionLost()));
      call
        ..start()
        ..requestFinished('table')
        ..setResultNext(isNext: true);
      await call.setMuted(muted: true);
      await call.hangUp();

      expect(call.state, const LiveEnded(TimeLimitReached()));
      expect(voice.isMuted, isFalse);
      expect(voice.hangUps, 1);
    });

    test(
      'should keep the first reason when the hang-up is confirmed',
      () async {
        startAndGetReady();
        await call.hangUp();

        voice.emit(const CallEnded(ConnectionLost()));

        expect(call.state, const LiveEnded(HungUp()));
      },
    );

    test('should stop listening to the voice when hung up', () async {
      startAndGetReady();

      await call.hangUp();

      expect(voice.isListenedTo, isFalse);
    });

    test('should stop listening to the voice when the call drops', () {
      startAndGetReady();

      voice.emit(const CallEnded(ConnectionLost()));

      expect(voice.isListenedTo, isFalse);
    });

    test('should stop listening to the voice when it went quiet', () {
      startAndGetReady();

      timers.elapse(const Duration(minutes: 2));

      expect(voice.isListenedTo, isFalse);
    });
  });

  group('Freeing the microphone', () {
    late Completer<void> microphone;
    late List<String> freed;

    setUp(() {
      microphone = Completer();
      freed = [];
      voice.freeMicrophone = () => microphone.future;
    });

    void hangUpAs(String name) =>
        unawaited(call.hangUp().then((_) => freed.add(name)));

    test('should let every hang-up wait for the same microphone', () async {
      startAndGetReady();
      hangUpAs('first');
      hangUpAs('second');
      await pumpEventQueue();
      expect(freed, isEmpty);

      microphone.complete();
      await pumpEventQueue();

      expect(freed, ['first', 'second']);
      expect(voice.hangUps, 1);
    });

    test('should wait for the microphone after it went quiet', () async {
      startAndGetReady();
      timers.elapse(const Duration(minutes: 2));
      hangUpAs('user');
      await pumpEventQueue();
      expect(freed, isEmpty);

      microphone.complete();
      await pumpEventQueue();

      expect(freed, ['user']);
    });

    test('should wait for the microphone after the call dropped', () async {
      startAndGetReady();
      voice.emit(const CallEnded(ConnectionLost()));
      hangUpAs('user');
      await pumpEventQueue();
      expect(freed, isEmpty);

      microphone.complete();
      await pumpEventQueue();

      expect(freed, ['user']);
    });

    test('should end quietly when nobody waits for a failed hang-up', () async {
      startAndGetReady();
      timers.elapse(const Duration(minutes: 2));

      microphone.completeError(Exception('Still in use'));
      await pumpEventQueue();

      expect(call.state, const LiveEnded(WentQuiet(Duration(minutes: 2))));
    });

    test('should tell whoever waits that a hang-up failed', () async {
      startAndGetReady();
      final hangUp = call.hangUp();

      microphone.completeError(Exception('Still in use'));

      await expectLater(hangUp, throwsException);
    });
  });

  group('Quiet time', () {
    test('should hang up once nobody has talked for the quiet time', () {
      startAndGetReady();

      timers.elapse(const Duration(minutes: 2));

      expect(call.state, const LiveEnded(WentQuiet(Duration(minutes: 2))));
      expect(voice.hangUps, 1);
    });

    test('should stay on the line just before the quiet time is over', () {
      startAndGetReady();

      timers.elapse(const Duration(minutes: 1, seconds: 59));

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should count again from the end of the last words', () {
      startAndGetReady();
      timers.elapse(const Duration(seconds: 90));
      voice
        ..emit(const UserStartedSpeaking())
        ..emit(const UserStoppedSpeaking());

      timers.elapse(const Duration(seconds: 90));

      expect(call.state, const LiveOngoing(phase: LivePhase.listening));
    });

    test('should wait while the user speaks', () {
      startAndGetReady();
      voice.emit(const UserStartedSpeaking());

      timers.elapse(const Duration(hours: 1));

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, isUserSpeaking: true),
      );
    });

    test('should wait while the voice talks', () {
      startAndGetReady();
      voice.emit(const VoiceStartedSpeaking());

      timers.elapse(const Duration(hours: 1));

      expect(call.state, const LiveOngoing(phase: LivePhase.talking));
    });

    test('should wait while Hermes works', () {
      startAndGetReady();
      voice.emit(_table);

      timers.elapse(const Duration(hours: 1));

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, openRequests: 1),
      );
    });

    test('should wait while a result is next', () {
      startAndGetReady();
      call.setResultNext(isNext: true);

      timers.elapse(const Duration(hours: 1));

      expect(
        call.state,
        const LiveOngoing(phase: LivePhase.listening, isResultNext: true),
      );
    });

    test('should wait while the call is starting', () {
      call.start();

      timers.elapse(const Duration(hours: 1));

      expect(call.state, const LiveOngoing());
    });

    test('should start counting when the last request finishes', () {
      startAndGetReady();
      voice.emit(_table);
      timers.elapse(const Duration(hours: 1));
      call.requestFinished('table');

      timers.elapse(const Duration(minutes: 2));

      expect(call.state, const LiveEnded(WentQuiet(Duration(minutes: 2))));
    });

    test('should hang up when muted in the middle of a sentence', () async {
      startAndGetReady();
      voice.emit(const UserStartedSpeaking());
      await call.setMuted(muted: true);

      timers.elapse(const Duration(minutes: 2));

      expect(call.state, const LiveEnded(WentQuiet(Duration(minutes: 2))));
    });

    test('should wait while on hold', () async {
      startAndGetReady();
      await call.setOnHold(onHold: true);

      timers.elapse(const Duration(hours: 1));

      expect(call.state, isA<LiveOngoing>());
    });

    test('should never hang up by itself without a quiet time', () {
      final patient = LiveCall(
        voice: voice,
        quietTime: null,
        startTimer: timers.start,
      )..start();
      voice.emit(const CallReady());

      timers.elapse(const Duration(hours: 1));

      expect(patient.state, const LiveOngoing(phase: LivePhase.listening));
    });
  });

  group('What it reports', () {
    test('should report each change of state once and then close', () async {
      final states = call.states.toList();
      call.start();
      voice
        ..emit(const CallReady())
        ..emit(const CallReady())
        ..emit(const VoiceStartedSpeaking())
        ..emit(const VoiceStartedSpeaking());
      await call.hangUp();

      expect(await states, const [
        LiveOngoing(),
        LiveOngoing(phase: LivePhase.listening),
        LiveOngoing(phase: LivePhase.talking),
        LiveEnded(HungUp()),
      ]);
    });

    test('should pass on what was finished and what was cut off', () async {
      const told = VoiceSaid(
        turnId: 'told',
        text: 'Canto da Vila has a table at 8:15.',
        turn: VoiceTurn.finished,
      );
      const interrupted = VoiceSaid(
        turnId: 'interrupted',
        text: 'The last tram',
        turn: VoiceTurn.cutOff,
      );
      final events = call.events.toList();
      call.start();
      voice
        ..emit(told)
        ..emit(interrupted)
        ..emit(const CallEnded(ConnectionLost()));

      expect(await events, const [
        told,
        interrupted,
        CallEnded(ConnectionLost()),
      ]);
    });

    test(
      'should pass on a request once when it is handed over twice',
      () async {
        final events = call.events.toList();
        call.start();
        voice
          ..emit(_table)
          ..emit(_table);
        await call.hangUp();

        expect(await events, const [_table]);
      },
    );
  });
}
