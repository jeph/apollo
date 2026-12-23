import 'dart:async';

import 'package:apollo/assistant/data/android_speech.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidSpeech', () {
    const channel = MethodChannel('apollo/speech');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late AndroidSpeech speech;
    late List<MethodCall> calls;

    void answer(Object? Function() result) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return result();
      });
    }

    Future<void> send(String method, Object? arguments) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          null,
        );

    setUp(() {
      calls = [];
      answer(() => null);
      speech = AndroidSpeech(channel);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => channel.setMethodCallHandler(null));
    });

    for (final (name, recognition) in [
      ('ready', SpeechRecognition.ready),
      ('download', SpeechRecognition.download),
      ('unsupported', SpeechRecognition.unsupported),
    ]) {
      test('should report $name recognition', () async {
        answer(
          () => {'recognition': name, 'language': 'Deutsch', 'interrupt': true},
        );
        final expected = (
          recognition: recognition,
          language: 'Deutsch',
          interrupt: true,
        );

        expect(await speech.status(), expected);
        expect(await speech.downloadLanguage(), expected);
        expect(calls, [
          isMethodCall('status', arguments: null),
          isMethodCall('downloadLanguage', arguments: null),
        ]);
      });
    }

    for (final malformed in [
      null,
      {'recognition': 'other', 'language': 'Deutsch', 'interrupt': true},
      {'recognition': 'ready', 'language': 1, 'interrupt': true},
      {'recognition': 'ready', 'language': 'Deutsch'},
    ]) {
      test('should fail on the malformed status $malformed', () async {
        answer(() => malformed);

        await expectLater(speech.status(), throwsA(SpeechFailure.failed));
      });
    }

    for (final (code, failure, reason) in [
      ('unavailable', SpeechFailure.unavailable, ListenFailure.unavailable),
      ('other', SpeechFailure.failed, ListenFailure.failed),
    ]) {
      test('should report $failure for the error code $code', () async {
        answer(() => throw PlatformException(code: code));

        await expectLater(speech.status(), throwsA(failure));
        expect(await speech.listen().toList(), [ListenFailed(reason)]);
        expect(await speech.speak('Hi').toList(), const [SpeechFailed()]);
      });
    }

    test('should be unavailable when Android has no speech host', () async {
      messenger.setMockMethodCallHandler(channel, null);

      await expectLater(speech.status(), throwsA(SpeechFailure.unavailable));
      expect(await speech.listen().toList(), const [
        ListenFailed(ListenFailure.unavailable),
      ]);
    });

    test('should report the voices Android offers', () async {
      answer(
        () => [
          {
            'id': 'en-gb-x-rjs-local',
            'accent': 'United Kingdom',
            'gender': 'male',
            'installed': false,
          },
          {
            'id': 'en-gb-x-new-local',
            'accent': 'United Kingdom',
            'gender': null,
            'installed': true,
          },
        ],
      );
      const expected = [
        (
          id: 'en-gb-x-rjs-local',
          accent: 'United Kingdom',
          gender: VoiceGender.male,
          isInstalled: false,
        ),
        (
          id: 'en-gb-x-new-local',
          accent: 'United Kingdom',
          gender: null,
          isInstalled: true,
        ),
      ];

      expect(await speech.voices(), expected);
      expect(await speech.downloadVoice('en-gb-x-rjs-local'), expected);
      expect(calls, [
        isMethodCall('voices', arguments: null),
        isMethodCall(
          'downloadVoice',
          arguments: {'voice': 'en-gb-x-rjs-local'},
        ),
      ]);
    });

    for (final malformed in [
      null,
      [
        {'id': 'en-gb-x-rjs-local'},
      ],
    ]) {
      test('should fail on the malformed voices $malformed', () async {
        answer(() => malformed);

        await expectLater(speech.voices(), throwsA(SpeechFailure.failed));
      });
    }

    test('should name the chosen voice when it speaks', () async {
      await speech
          .speak('Hi', voice: 'en-gb-x-rjs-local')
          .listen(null)
          .cancel();

      expect(
        calls.first,
        isMethodCall(
          'speak',
          arguments: {'id': 1, 'text': 'Hi', 'voice': 'en-gb-x-rjs-local'},
        ),
      );
    });

    test('should start only when subscribed', () async {
      final heard = speech.listen();
      final spoken = speech.speak('Hi');
      expect(calls, isEmpty);

      final listening = heard.listen(null);
      final speaking = spoken.listen(null);
      addTearDown(listening.cancel);
      addTearDown(speaking.cancel);

      expect(calls, [
        isMethodCall('listen', arguments: {'id': 1}),
        isMethodCall('speak', arguments: {'id': 2, 'text': 'Hi'}),
      ]);
    });

    test('should tell Android when it listens over a reply', () async {
      await speech.listen(overReply: true).listen(null).cancel();

      expect(
        calls.first,
        isMethodCall('listen', arguments: {'id': 1, 'overReply': true}),
      );
    });

    test(
      'should close after the final text without stopping Android',
      () async {
        final heard = speech.listen().toList();

        await send('partial', {'id': 1, 'text': 'What'});
        await send('heard', {'id': 1, 'text': 'What time is it'});

        expect(await heard, const [
          HeardPartial('What'),
          Heard('What time is it'),
        ]);
        expect(calls, [
          isMethodCall('listen', arguments: {'id': 1}),
        ]);
      },
    );

    for (final (name, reason) in [
      ('silence', ListenFailure.silence),
      ('permission', ListenFailure.permission),
      ('language', ListenFailure.language),
      ('unavailable', ListenFailure.unavailable),
      ('failed', ListenFailure.failed),
    ]) {
      test('should end listening with the reason $name', () async {
        final heard = speech.listen().toList();

        await send('listenFailed', {'id': 1, 'reason': name});

        expect(await heard, [ListenFailed(reason)]);
      });
    }

    test('should ignore malformed listening calls', () async {
      final heard = speech.listen().toList();

      await send('partial', null);
      await send('partial', {'id': '1', 'text': 'no'});
      await send('heard', {'id': 1, 'text': ''});
      await send('listenFailed', {'id': 1, 'reason': 'other'});
      await send('heard', {'id': 1, 'text': 'yes'});

      expect(await heard, const [Heard('yes')]);
    });

    test('should stop listening exactly once when cancelled', () async {
      final subscription = speech.listen().listen(null);

      await subscription.cancel();
      await subscription.cancel();

      expect(calls, [
        isMethodCall('listen', arguments: {'id': 1}),
        isMethodCall('stopListening', arguments: null),
      ]);
    });

    test('should drop events from a cancelled request', () async {
      final events = <ListenEvent>[];
      await speech.listen().listen(events.add).cancel();
      final heard = speech.listen().toList();

      await send('heard', {'id': 1, 'text': 'old'});
      await send('heard', {'id': 2, 'text': 'new'});

      expect(await heard, const [Heard('new')]);
      expect(events, isEmpty);
    });

    test('should close replaced listening and leave the new one', () async {
      final replacedClosed = Completer<void>();
      final replaced = speech.listen().listen(
        null,
        onDone: replacedClosed.complete,
      );
      final heard = speech.listen().toList();

      await replacedClosed.future;
      await replaced.cancel();
      await send('heard', {'id': 1, 'text': 'old'});
      await send('heard', {'id': 2, 'text': 'new'});

      expect(await heard, const [Heard('new')]);
      expect(calls, [
        isMethodCall('listen', arguments: {'id': 1}),
        isMethodCall('listen', arguments: {'id': 2}),
      ]);
    });

    test('should finish only while listening', () async {
      await speech.finish();
      final heard = speech.listen().toList();
      await speech.finish();
      await send('heard', {'id': 1, 'text': 'Send this'});
      await heard;
      await speech.finish();

      expect(calls, [
        isMethodCall('listen', arguments: {'id': 1}),
        isMethodCall('finishListening', arguments: null),
      ]);
    });

    test('should report spoken ranges and close when done', () async {
      final spoken = speech.speak('Hello there').toList();

      await send('progress', {'id': 1, 'start': 6, 'end': 11});
      await send('progress', {'id': 1, 'start': 4, 'end': 2});
      await send('progress', {'id': 1, 'start': -1, 'end': 2});
      await send('spoken', {'id': 1});

      expect(await spoken, const [Speaking(6, 11), Spoken()]);
      expect(calls, [
        isMethodCall('speak', arguments: {'id': 1, 'text': 'Hello there'}),
      ]);
    });

    test('should close when Android cannot speak', () async {
      final spoken = speech.speak('Hello').toList();

      await send('speechFailed', {'id': 1});

      expect(await spoken, const [SpeechFailed()]);
    });

    test('should stop speaking exactly once when cancelled', () async {
      final subscription = speech.speak('Hello').listen(null);

      await subscription.cancel();
      await subscription.cancel();

      expect(calls, [
        isMethodCall('speak', arguments: {'id': 1, 'text': 'Hello'}),
        isMethodCall('stopSpeaking', arguments: null),
      ]);
    });

    test('should keep old speech events out of its replacement', () async {
      final replaced = speech.speak('First').toList();
      final spoken = speech.speak('Second').toList();

      await send('progress', {'id': 1, 'start': 0, 'end': 5});
      await send('spoken', {'id': 1});
      await send('spoken', {'id': 2});

      expect(await replaced, isEmpty);
      expect(await spoken, const [Spoken()]);
    });

    test('should keep listening when speech is cancelled', () async {
      final heard = speech.listen().toList();
      await speech.speak('Hello').listen(null).cancel();

      await send('heard', {'id': 1, 'text': 'Still here'});

      expect(await heard, const [Heard('Still here')]);
    });
  });
}
