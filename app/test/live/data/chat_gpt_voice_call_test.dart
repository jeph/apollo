import 'dart:async';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/live/data/chat_gpt_voice_call.dart';
import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import '../domain/fake_timers.dart';
import 'fake_voice_line.dart';

final class _FakeCallStarter implements CallStarter {
  ({String offer, String conversationId, String? voice})? request;
  Future<String> Function() reply = () async => 'the answer';

  @override
  Future<String> answer(
    String offer, {
    required String conversationId,
    String? voice,
  }) {
    request = (offer: offer, conversationId: conversationId, voice: voice);
    return reply();
  }
}

final class _RecordingLogSink implements LogSink {
  final messages = <String>[];

  @override
  void write(LogEntry entry) => messages.add(entry.message);
}

const _started = {'type': 'session.started'};
const _close = {'type': 'session.close'};
const _result = Telling(kind: NewsKind.result, text: 'All done.');

void main() {
  late FakeVoiceLine line;
  late _FakeCallStarter starter;
  late FakeTimers timers;
  late Future<VoiceLine> Function() openLine;
  late ChatGptVoiceCall call;
  late _RecordingLogSink log;
  late List<VoiceEvent> events;

  setUp(() {
    line = FakeVoiceLine();
    starter = _FakeCallStarter();
    timers = FakeTimers();
    openLine = () async => line;
    events = [];
    log = _RecordingLogSink();
    call = ChatGptVoiceCall(
      openLine: () => openLine(),
      starter: starter,
      conversationId: 'chat',
      voice: 'juniper',
      startTimer: timers.start,
      log: FilteringAppLogger(minimumLevel: LogLevel.debug, sink: log),
    );
  });

  Future<void> start() async {
    call.start().listen(events.add);
    await pumpEventQueue();
  }

  Future<void> startAndGetReady() async {
    await start();
    line
      ..report(const LineConnected())
      ..receive(_started);
    await pumpEventQueue();
  }

  group('Starting', () {
    test('should be ready once OpenAI has answered the offer', () async {
      await startAndGetReady();

      expect(starter.request, (
        offer: 'the offer',
        conversationId: 'chat',
        voice: 'juniper',
      ));
      expect(line.answer, 'the answer');
      expect(line.isMicrophoneOn, isTrue);
      expect(events, const [CallReady()]);
    });

    test('should start muted when muted before it is ready', () async {
      await call.setMuted(muted: true);

      await startAndGetReady();

      expect(line.isMicrophoneOn, isFalse);
    });

    test('should start silent when put on hold before it is ready', () async {
      await call.setAudible(audible: false);

      await startAndGetReady();

      expect(line.isVoiceOn, isFalse);
    });

    test('should end with the reason when it is refused', () async {
      final usedUp = UsedUp(resetsAt: DateTime.utc(2026, 12, 25, 8));
      starter.reply = () => Future.error(usedUp);

      await start();

      expect(events, [CallEnded(usedUp)]);
      expect(line.isClosed, isTrue);
    });

    test('should be unavailable without a microphone', () async {
      openLine = () => Future.error(const VoiceLineException('open'));

      await start();
      await call.hangUp();

      expect(events, const [CallEnded(CallUnavailable())]);
    });

    test('should give up when the microphone never opens', () async {
      openLine = () => Completer<VoiceLine>().future;
      await start();

      timers.elapse(const Duration(seconds: 5));
      await pumpEventQueue();

      expect(events, const [CallEnded(CallUnavailable())]);
    });

    for (final step in const ['offer', 'accept']) {
      test('should free the microphone when "$step" fails', () async {
        line.brokenStep = step;

        await start();

        expect(events, const [CallEnded(CallUnavailable())]);
        expect(line.isClosed, isTrue);
      });
    }

    test('should give up when the connection never comes up', () async {
      await start();

      timers.elapse(const Duration(seconds: 15));
      await pumpEventQueue();

      expect(events, const [CallEnded(CallUnavailable())]);
      expect(line.isClosed, isTrue);
      expect(log.messages, [
        'No working line to OpenAI in time (connected: false, ready: false)',
      ]);
    });

    test('should log when OpenAI stays silent on a working line', () async {
      await start();
      line.report(const LineConnected());

      timers.elapse(const Duration(seconds: 15));
      await pumpEventQueue();

      expect(log.messages, [
        'No working line to OpenAI in time (connected: true, ready: false)',
      ]);
    });
  });

  group('Talking to the voice', () {
    test('should send what it should tell and what it should know', () async {
      await startAndGetReady();

      await call.say(_result);
      await call.note('Still looking.');

      expect(line.sent, [
        containsPair('channel', 'speakable'),
        containsPair('channel', 'commentary'),
      ]);
    });

    test('should send nothing before it is ready or after the end', () async {
      await start();
      await call.say(_result);
      line
        ..report(const LineConnected())
        ..receive(_started)
        ..receive({'type': 'session.closed', 'reason': 'expired'});

      await call.say(_result);
      await call.note('Still looking.');

      expect(line.sent, isEmpty);
    });

    test('should go on when a message cannot be sent', () async {
      await startAndGetReady();
      line.brokenStep = 'send';

      await call.say(_result);

      expect(events, const [CallReady()]);
    });

    test('should say it again shorter when it was dropped', () async {
      await startAndGetReady();
      await call.say(
        Telling(kind: NewsKind.result, text: '7, ' * 500, isSummary: true),
      );

      line.receive({
        'type': 'error',
        'error': {
          'code': 'invalid_value',
          'message': 'Context append text must not exceed 500 tokens.',
        },
      });

      expect(line.sent, hasLength(2));
      expect(events, const [CallReady()]);
    });

    test('should mute and unmute without ending the call', () async {
      await startAndGetReady();

      await call.setMuted(muted: true);
      final wasOnWhileMuted = line.isMicrophoneOn;
      timers.elapse(const Duration(minutes: 5));
      await call.setMuted(muted: false);

      expect(wasOnWhileMuted, isFalse);
      expect(line.isMicrophoneOn, isTrue);
      expect(events, const [CallReady()]);
    });
  });

  group('Losing the connection', () {
    test('should go on when the connection comes back', () async {
      await startAndGetReady();

      line.report(const LineInterrupted());
      timers.elapse(const Duration(seconds: 14));
      line.report(const LineConnected());
      timers.elapse(const Duration(minutes: 5));

      expect(events, const [CallReady()]);
    });

    test('should end when the connection does not come back', () async {
      await startAndGetReady();

      line.report(const LineInterrupted());
      timers.elapse(const Duration(seconds: 10));
      line.report(const LineInterrupted());
      timers.elapse(const Duration(seconds: 5));
      await pumpEventQueue();

      expect(events, const [CallReady(), CallEnded(ConnectionLost())]);
      expect(line.isClosed, isTrue);
    });

    test('should end at once when OpenAI closes without a word', () async {
      await startAndGetReady();

      line.report(const LineClosed());
      await pumpEventQueue();

      expect(events, const [CallReady(), CallEnded(ConnectionLost())]);
      expect(line.isClosed, isTrue);
    });

    test('should be unavailable when it closes before it is ready', () async {
      await start();

      line.report(const LineClosed());
      await pumpEventQueue();

      expect(events, const [CallEnded(CallUnavailable())]);
      expect(log.messages, [
        'The line to OpenAI closed (connected: false, ready: false)',
      ]);
    });
  });

  group('Hanging up', () {
    test('should say goodbye in silence before it closes', () async {
      await startAndGetReady();
      var isFree = false;

      unawaited(call.hangUp().then((_) => isFree = true));
      await pumpEventQueue();
      expect(line.sent, [_close]);
      expect(line.isSilent, isTrue);
      expect(isFree, isFalse);

      line.receive({'type': 'session.closed', 'reason': 'client_request'});
      await pumpEventQueue();
      expect(isFree, isTrue);
      expect(line.isClosed, isTrue);
      expect(events, const [CallReady(), CallEnded(HungUp())]);
    });

    test('should not wait long for the confirmation', () async {
      await startAndGetReady();
      final hangUp = call.hangUp();
      await pumpEventQueue();

      timers.elapse(const Duration(seconds: 1));
      await hangUp;

      expect(line.isClosed, isTrue);
      expect(events, const [CallReady(), CallEnded(HungUp())]);
    });

    test('should say goodbye once when hung up twice', () async {
      await startAndGetReady();

      final hangUps = Future.wait([call.hangUp(), call.hangUp()]);
      await pumpEventQueue();
      line.report(const LineClosed());
      await hangUps;

      expect(line.sent, [_close]);
      expect(events, const [CallReady(), CallEnded(HungUp())]);
    });

    test('should close at once when the goodbye cannot be sent', () async {
      await startAndGetReady();
      line.brokenStep = 'send';

      await call.hangUp();

      expect(line.isClosed, isTrue);
    });

    test('should close at once while the connection is away', () async {
      await startAndGetReady();
      line.report(const LineInterrupted());

      await call.hangUp();

      expect(line.sent, isEmpty);
      expect(line.isClosed, isTrue);
    });

    test('should wait for a microphone that is still opening', () async {
      final opening = Completer<VoiceLine>();
      openLine = () => opening.future;
      await start();
      var isFree = false;
      unawaited(call.hangUp().then((_) => isFree = true));
      await pumpEventQueue();
      expect(isFree, isFalse);

      opening.complete(line);
      await pumpEventQueue();

      expect(isFree, isTrue);
      expect(line.isClosed, isTrue);
      expect(starter.request, isNull);
      expect(events, const [CallEnded(HungUp())]);
    });

    test('should not wait forever for a microphone', () async {
      final opening = Completer<VoiceLine>();
      openLine = () => opening.future;
      await start();
      final hangUp = call.hangUp();

      timers.elapse(const Duration(seconds: 5));
      await hangUp;
      await pumpEventQueue();
      expect(events, const [CallEnded(HungUp())]);

      opening.complete(line);
      await pumpEventQueue();
      expect(line.isClosed, isTrue);
    });

    test('should not wait for an answer that is still coming', () async {
      final answer = Completer<String>();
      starter.reply = () => answer.future;
      await start();

      await call.hangUp();
      expect(line.isClosed, isTrue);

      answer.complete('the answer');
      await pumpEventQueue();
      expect(line.answer, isNull);
      expect(events, const [CallEnded(HungUp())]);
    });

    test('should wait for the microphone after OpenAI ended it', () async {
      await startAndGetReady();
      line.receive({'type': 'session.closed', 'reason': 'expired'});

      await call.hangUp();

      expect(line.isClosed, isTrue);
      expect(line.sent, isEmpty);
      expect(events, const [CallReady(), CallEnded(TimeLimitReached())]);
    });

    test('should tell whoever hangs up that closing failed', () async {
      await startAndGetReady();
      line
        ..brokenStep = 'close'
        ..report(const LineClosed());

      await expectLater(call.hangUp(), throwsA(isA<VoiceLineException>()));
    });

    test('should never open the microphone once it was hung up', () async {
      await call.hangUp();
      var opened = false;
      openLine = () async {
        opened = true;
        return line;
      };

      await start();

      expect(opened, isFalse);
      expect(events, const [CallEnded(HungUp())]);
    });
  });

  group('Loudness', () {
    late List<double> microphone;

    setUp(() => microphone = []);

    Future<void> measure() async {
      timers.elapse(const Duration(milliseconds: 100));
      await pumpEventQueue();
    }

    test('should measure the user ten times a second', () async {
      call.microphoneLevel.listen(microphone.add);
      await startAndGetReady();

      line.loudness = 0.25;
      await measure();
      line.loudness = 0.75;
      await measure();

      expect(microphone, [0.25, 0.75]);
    });

    test('should measure nothing while nobody listens', () async {
      await startAndGetReady();
      final listener = call.microphoneLevel.listen((_) {});
      await measure();
      await listener.cancel();

      await measure();
      await measure();
      await measure();

      expect(line.measurements, lessThanOrEqualTo(2));
    });

    test('should hear nothing from a muted microphone', () async {
      call.microphoneLevel.listen(microphone.add);
      await startAndGetReady();
      line.loudness = 0.25;

      await call.setMuted(muted: true);
      await measure();

      expect(microphone, [0]);
    });

    test('should fall silent when it cannot measure', () async {
      call.microphoneLevel.listen(microphone.add);
      await startAndGetReady();
      line.brokenStep = 'microphoneLevel';

      await measure();

      expect(microphone, [0]);
    });

    test('should stop measuring when the call ends', () async {
      final heard = call.microphoneLevel.toList();
      await startAndGetReady();
      line.receive({'type': 'session.closed', 'reason': 'expired'});

      await measure();

      expect(await heard, isEmpty);
      expect(line.measurements, 0);
    });
  });
}
