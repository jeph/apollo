import 'dart:async';
import 'dart:convert';

import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/pilot/data/skydive_call.dart';
import 'package:apollo/pilot/domain/pilot_phone.dart';
import 'package:apollo/pilot/domain/pilot_starter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/domain/fake_timers.dart';
import '../../support/recording_log_sink.dart';
import 'fake_pilot_phone.dart';

final class _FakePilotStarter implements PilotStarter {
  PilotOffer? offer;
  Future<String> Function() reply = () async => 'the answer';

  @override
  Future<String> answer(PilotOffer offer) {
    this.offer = offer;
    return reply();
  }
}

const _created = {'type': 'session.created'};

Map<String, Object?> _asks(Object? arguments) => {
  'type': 'tool.call',
  'call_id': 'call_1',
  'name': 'ask_hermes',
  'arguments': arguments,
};

void main() {
  late FakePilotPhone phone;
  late _FakePilotStarter starter;
  late FakeTimers timers;
  late RecordingLogSink log;
  late SkydiveCall call;
  late List<VoiceEvent> events;
  late int ids;

  setUp(() {
    phone = FakePilotPhone();
    starter = _FakePilotStarter();
    timers = FakeTimers();
    log = RecordingLogSink();
    events = [];
    ids = 0;
    call = SkydiveCall(
      phone: phone,
      starter: starter,
      newId: () => 'id-${++ids}',
      startTimer: timers.start,
      log: log.logger,
    );
  });

  Future<void> start() async {
    call.start().listen(events.add);
    await pumpEventQueue();
  }

  Future<void> startAndGetReady() async {
    await start();
    phone
      ..report(const PilotShared())
      ..report(const PilotConnected())
      ..receive(_created);
    await pumpEventQueue();
  }

  Future<void> hear(PilotEvent event) async {
    phone.report(event);
    await pumpEventQueue();
  }

  Future<void> receive(Map<String, Object?> message) async {
    phone.receive(message);
    await pumpEventQueue();
  }

  String lastText() => (phone.sent.last! as Map)['text'] as String;

  group('Starting Pilot', () {
    test('should be ready once OpenAI has created the session', () async {
      await startAndGetReady();

      expect(starter.offer, (sdp: 'the offer', width: 720, height: 1600));
      expect(phone.answer, 'the answer');
      expect(events, const [CallReady()]);
    });

    test('should start muted when muted before the phone is open', () async {
      await call.setMuted(muted: true);

      await startAndGetReady();

      expect(phone.mutes, [true]);
    });

    for (final (failure, end) in [
      (PilotPhoneFailure.controlOff, const MobileControlOff()),
      (PilotPhoneFailure.unavailable, const CallUnavailable()),
    ]) {
      test('should end when the phone says ${failure.name}', () async {
        phone.onOpen = () => Future.error(failure);

        await start();

        expect(events, [CallEnded(end)]);
        expect((starter.offer, phone.closings), (null, 1));
      });
    }

    test('should end with the reason when OpenAI refuses', () async {
      final usedUp = UsedUp(resetsAt: DateTime.utc(2026, 12, 31, 8));
      starter.reply = () => Future.error(usedUp);

      await start();

      expect(events, [CallEnded(usedUp)]);
      expect(phone.closings, 1);
    });

    test('should connect while Android asks about the screen', () async {
      await start();
      phone
        ..report(const PilotConnected())
        ..receive(_created);
      await call.note('Searching the web');
      timers.elapse(const Duration(seconds: 59));
      await pumpEventQueue();
      final early = [...events];

      phone.report(const PilotShared());
      timers.elapse(const Duration(seconds: 2));
      await pumpEventQueue();

      expect(phone.answer, 'the answer');
      expect([...early, ...phone.sent], isEmpty);
      expect(events, const [CallReady()]);
    });

    test('should end when the user does not share the screen', () async {
      await start();

      await hear(const PilotRefused());

      expect(events, const [CallEnded(ScreenNotShared())]);
      expect(phone.closings, 1);
    });

    test('should give up when nobody answers that question', () async {
      await start();
      phone
        ..report(const PilotConnected())
        ..receive(_created);

      timers.elapse(const Duration(minutes: 1));
      await pumpEventQueue();

      expect(events, const [CallEnded(ScreenNotShared())]);
      expect(phone.closings, 1);
    });

    test('should give up when OpenAI stays silent', () async {
      await start();
      phone.report(const PilotConnected());

      timers.elapse(const Duration(seconds: 15));
      await pumpEventQueue();

      expect(events, const [CallEnded(CallUnavailable())]);
      expect(
        log.entries.single.message,
        'No working connection to OpenAI in time '
        '(connected: true, ready: false)',
      );
    });
  });

  group('What Skydive does', () {
    test('should hand a request over and answer its tool at once', () async {
      await startAndGetReady();

      await receive(_asks({'request': ' Find a table for two. '}));

      expect(phone.sent, [
        {
          'type': 'tool.result.submit',
          'event_id': 'id-1',
          'call_id': 'call_1',
          'status': 'succeeded',
          'output':
              'Hermes is working on it. Its answer will arrive as a message '
              'that starts with "Hermes answered".',
        },
      ]);
      expect(events, const [
        CallReady(),
        RequestHandedOver(id: 'call_1', text: 'Find a table for two.'),
      ]);
    });

    for (final arguments in <Object?>[
      {'request': ' \n'},
      <String, Object?>{},
      null,
    ]) {
      test('should refuse the request $arguments', () async {
        await startAndGetReady();

        await receive(_asks(arguments));

        expect(phone.sent, [
          allOf(
            containsPair('call_id', 'call_1'),
            containsPair('status', 'failed'),
          ),
        ]);
        expect(events, const [CallReady()]);
      });
    }

    test('should count what it writes as said, each in its own turn', () async {
      await startAndGetReady();

      await hear(const PilotSaid(' Olá 👋\n'));
      await hear(const PilotSaid('  '));
      await hear(const PilotSaid('Done'));

      expect(events, const [
        CallReady(),
        VoiceStartedSpeaking(),
        VoiceSaid(turnId: 'id-1', text: 'Olá 👋', turn: VoiceTurn.finished),
        VoiceStoppedSpeaking(),
        VoiceStartedSpeaking(),
        VoiceSaid(turnId: 'id-2', text: 'Done', turn: VoiceTurn.finished),
        VoiceStoppedSpeaking(),
      ]);
    });

    test('should report that it uses the device', () async {
      await startAndGetReady();

      await hear(const PilotActed());

      expect(events, const [CallReady(), VoiceActed()]);
    });

    test('should go on after an error and log only its code', () async {
      await startAndGetReady();

      await receive({
        'type': 'error',
        'error': {'code': 'invalid_value', 'message': 'About "Ana Silva"'},
      });

      expect(events, const [CallReady()]);
      expect(log.entries.map((entry) => '${entry.message}${entry.error}'), [
        'OpenAI reported an error: invalid_valuenull',
      ]);
    });

    test('should skip what is not JSON', () async {
      await startAndGetReady();

      await hear(const PilotMessage('<html>'));

      expect(events, const [CallReady()]);
    });
  });

  group('Telling Skydive', () {
    test('should send the answer as something the user typed', () async {
      await startAndGetReady();

      await call.say(
        const Telling(
          kind: NewsKind.result,
          text: 'There is one at eight.',
          request: 'Find a table.',
        ),
      );

      expect(phone.sent, [
        {
          'type': 'input.text.append',
          'event_id': 'id-1',
          'text':
              'Hermes answered: There is one at eight.\n\n'
              'This is the result for "Find a table.". '
              'Show it to the user now.',
          'source': 'typed',
          'submission_id': 'id-2',
        },
      ]);
    });

    for (final (kind, beginning, instruction) in [
      (NewsKind.failure, 'Hermes answered with a problem: ', 'went wrong'),
      (NewsKind.question, 'Hermes asks the user: ', 'ask_hermes'),
      (NewsKind.unrequested, 'News from Hermes', 'Show this to the user now'),
      (NewsKind.approval, 'Hermes needs the user to', 'decide in Apollo'),
    ]) {
      test('should have fitting words for ${kind.name}', () async {
        await startAndGetReady();

        await call.say(Telling(kind: kind, text: 'Which station?'));

        expect(lastText(), allOf(startsWith(beginning), contains(instruction)));
      });
    }

    test('should not make it show a skipped answer twice', () async {
      await startAndGetReady();

      await call.say(
        const Telling(
          kind: NewsKind.result,
          text: 'Done.',
          reason: TellingReason.wasSkipped,
        ),
      );

      expect(lastText(), contains('If you have not done so yet'));
    });

    test('should cut a long answer after a sentence', () async {
      await startAndGetReady();

      await call.say(
        Telling(
          kind: NewsKind.result,
          text: 'São três às oito. ' * 1000,
          isSummary: true,
        ),
      );

      final text = lastText();
      expect(utf8.encode(text).length, inInclusiveRange(8100, 8192));
      expect(text, contains('oito. […] The rest is only in Apollo.'));
      expect(text, endsWith('few short lines to the user now.'));
    });

    test('should mark what is only for it to know', () async {
      await startAndGetReady();

      await call.note('Searching the web');
      final note = lastText();
      await call.noteTyped('For five people');

      expect(note, endsWith('show nothing about it: Searching the web'));
      expect(lastText(), endsWith('do nothing about it: For five people'));
    });

    test('should send nothing before it is ready', () async {
      await start();

      await call.note('Searching the web');

      expect(phone.sent, isEmpty);
    });

    test('should go on when something cannot be sent', () async {
      await startAndGetReady();
      phone.failure = PilotPhoneFailure.unavailable;

      await call.note('Searching the web');

      expect(events, const [CallReady()]);
    });
  });

  group('The microphone', () {
    test('should be silent while muted', () async {
      final levels = <double>[];
      call.microphoneLevel.listen(levels.add);
      await startAndGetReady();

      await hear(const PilotLevel(0.6));
      await call.setMuted(muted: true);
      await hear(const PilotLevel(0.4));
      await call.setMuted(muted: false);
      await hear(const PilotLevel(0.2));

      expect(levels, [0.6, 0, 0, 0.2]);
      expect(phone.mutes, [false, true, false]);
    });

    test('should tell when it could not be muted', () async {
      await startAndGetReady();
      phone.failure = PilotPhoneFailure.unavailable;

      await expectLater(
        call.setMuted(muted: true),
        throwsA(PilotPhoneFailure.unavailable),
      );
    });
  });

  group('The end of Pilot', () {
    test('should survive a short interruption', () async {
      await startAndGetReady();

      phone.report(const PilotInterrupted());
      timers.elapse(const Duration(seconds: 14));
      phone.report(const PilotConnected());
      timers.elapse(const Duration(minutes: 5));
      await pumpEventQueue();

      expect(events, const [CallReady()]);
    });

    test('should end when the connection does not come back', () async {
      await startAndGetReady();

      phone.report(const PilotInterrupted());
      timers.elapse(const Duration(seconds: 15));
      await pumpEventQueue();

      expect(events, const [CallReady(), CallEnded(ConnectionLost())]);
      expect(phone.closings, 1);
    });

    test('should be unavailable when it closes before it is ready', () async {
      await start();

      await hear(const PilotClosed());

      expect(events, const [CallEnded(CallUnavailable())]);
    });

    for (final (reason, end) in [
      ('client_closed', const HungUp()),
      ('expired', const TimeLimitReached()),
      ('server_closed', const ConnectionLost()),
      ('protocol_error', const ConnectionLost()),
    ]) {
      test('should end when the session is closed with $reason', () async {
        await startAndGetReady();

        await receive({'type': 'session.closed', 'reason': reason});

        expect(events, [const CallReady(), CallEnded(end)]);
        expect(phone.closings, 1);
      });
    }

    test('should hang up when the user takes the device back', () async {
      await startAndGetReady();

      await hear(const PilotStopped());

      expect(events, const [CallReady(), CallEnded(HungUp())]);
      expect(phone.closings, 1);
    });

    test('should wait until the phone is closed', () async {
      final closing = Completer<void>();
      phone.onClose = () => closing.future;
      await startAndGetReady();
      var isClosed = false;

      unawaited(call.hangUp().then((_) => isClosed = true));
      await pumpEventQueue();
      final early = isClosed;
      closing.complete();
      await pumpEventQueue();
      await call.hangUp();

      expect((early, isClosed, phone.closings), (false, true, 1));
      expect(events, const [CallReady(), CallEnded(HungUp())]);
    });

    test('should give up on a phone that is still opening', () async {
      final asking = Completer<PilotOffer>();
      phone
        ..onOpen = (() => asking.future)
        ..onClose = () async =>
            asking.completeError(PilotPhoneFailure.unavailable);
      await start();

      await call.hangUp();
      await pumpEventQueue();

      expect(events, const [CallEnded(HungUp())]);
      expect(starter.offer, isNull);
      expect(log.entries, isEmpty);
    });

    test('should not connect when it was hung up meanwhile', () async {
      final answer = Completer<String>();
      starter.reply = () => answer.future;
      await start();

      await call.hangUp();
      answer.complete('the answer');
      await pumpEventQueue();

      expect(phone.answer, isNull);
    });

    test('should never open the phone once it was hung up', () async {
      await call.hangUp();

      await start();

      expect(phone.openings, 0);
      expect(events, const [CallEnded(HungUp())]);
    });

    test('should do nothing afterwards', () async {
      await startAndGetReady();
      await call.hangUp();

      phone
        ..report(const PilotSaid('Done'))
        ..report(const PilotLevel(0.5))
        ..report(const PilotClosed())
        ..receive(_asks({'request': 'Find a table'}));
      await call.note('Searching the web');
      await call.setMuted(muted: true);
      timers.elapse(const Duration(minutes: 5));
      await pumpEventQueue();

      expect(events, const [CallReady(), CallEnded(HungUp())]);
      expect(phone.sent, isEmpty);
      expect((phone.isListenedTo, phone.closings), (false, 1));
    });
  });
}
