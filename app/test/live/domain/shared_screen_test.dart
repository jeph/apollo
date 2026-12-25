import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/screen_reader.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/shared_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_screen_reader.dart';
import 'fake_screen_share.dart';
import 'fake_timers.dart';
import 'fake_voice_call.dart';

const _question = 'When does it leave?';
const _declined = ScreenShareRefused(ScreenShareRefusal.declined);

ScreenPicture _picture(int number) =>
    ScreenPicture(Uint8List.fromList([number]));

void main() {
  late FakeScreenShare phone;
  late FakeScreenReader reader;
  late FakeVoiceCall voice;
  late FakeTimers timers;
  late List<ScreenSharing> states;
  late List<SharingProblem> problems;
  late SharedScreen screen;
  late bool isAnswering;

  setUp(() {
    phone = FakeScreenShare();
    reader = FakeScreenReader();
    voice = FakeVoiceCall();
    timers = FakeTimers();
    states = [];
    problems = [];
    isAnswering = false;
    screen = SharedScreen(
      screen: (share: phone, reader: reader),
      voice: voice,
      startTimer: timers.start,
      isAnswering: () => isAnswering,
      onActivity: () {},
      onChanged: () => states.add(screen.state),
      onProblem: problems.add,
    );
  });

  Future<void> android(List<ScreenShareEvent> events) async {
    events.forEach(phone.emit);
    await pumpEventQueue();
  }

  Future<void> share() async {
    screen
      ..onCallReady()
      ..start();
    await android(const [ScreenShareStarted()]);
  }

  Future<void> takeNote(int picture, String? text) async {
    reader.notes[picture]!.complete(text);
    await pumpEventQueue();
  }

  group('Sharing', () {
    test('should follow Android from its question to its end', () async {
      screen.start();
      await android(const [
        ScreenShareStarted(),
        ScreenUnseen(ScreenObstacle.blocked),
        ScreenShareEnded(ScreenShareEnding.locked),
      ]);

      expect(states, const [
        AskingToShare(),
        Sharing(),
        Sharing(obstacle: ScreenObstacle.blocked),
        NotSharing(),
      ]);
    });

    test('should see again once the app lets itself be shown', () async {
      await share();

      await android([const ScreenUnseen(ScreenObstacle.blocked), _picture(1)]);

      expect(states.last, const Sharing());
    });

    for (final (refusal, problem) in const [
      (ScreenShareRefusal.declined, null),
      (ScreenShareRefusal.background, SharingProblem.unavailable),
      (ScreenShareRefusal.unavailable, SharingProblem.unavailable),
    ]) {
      test('should be over when refused as ${refusal.name}', () async {
        screen.start();

        await android([ScreenShareRefused(refusal)]);

        expect(states.last, NotSharing(problem: problem));
        expect(problems, [?problem]);
      });
    }

    test('should say that a screenshot ended it', () async {
      await share();

      await android(const [ScreenShareEnded(ScreenShareEnding.screenshot)]);

      expect(states.last, const NotSharing(problem: SharingProblem.screenshot));
      expect(problems, [SharingProblem.screenshot]);
    });

    test('should ask only once at a time', () {
      screen
        ..start()
        ..start();

      expect(phone.asks, 1);
    });

    test('should withdraw the question or stop', () async {
      screen
        ..start()
        ..stop();
      final afterQuestion = phone.isShared;
      await share();
      screen.stop();

      expect((afterQuestion, phone.isShared), (false, false));
      expect(screen.state, const NotSharing());
    });
  });

  group('What the voice knows', () {
    test('should always be the newest screen', () async {
      await share();
      await android([_picture(1)]);
      await takeNote(1, 'A chat');
      await android([const ScreenChanged(), _picture(2)]);
      await takeNote(2, 'A map');
      await android(const [ScreenShareEnded(ScreenShareEnding.stopped)]);

      expect(voice.screenReports, const [
        ScreenShared(),
        ScreenDescribed('A chat'),
        ScreenMovedOn(),
        ScreenDescribed('A map'),
        ScreenNoLongerShared(),
      ]);
    });

    test('should not be a note that comes too late', () async {
      await share();
      await android([_picture(1), const ScreenChanged()]);
      await takeNote(1, 'A chat');
      await android([_picture(2), _picture(3)]);
      await takeNote(2, 'A map');
      await android(const [ScreenShareEnded(ScreenShareEnding.stopped)]);
      await takeNote(3, 'A mail');

      expect(voice.screenReports, const [
        ScreenShared(),
        ScreenNoLongerShared(),
      ]);
    });

    test('should wait while the user still gets an answer', () async {
      await share();
      await android([_picture(1)]);
      await takeNote(1, 'A chat');
      isAnswering = true;
      await android([const ScreenChanged(), _picture(2)]);
      await takeNote(2, 'A map');
      final meanwhile = [...voice.screenReports];

      isAnswering = false;
      screen.catchUp();

      expect(meanwhile.last, const ScreenMovedOn());
      expect(voice.screenReports.skip(meanwhile.length), const [
        ScreenDescribed('A map'),
      ]);
    });

    test('should include sharing even while the first note waits', () async {
      isAnswering = true;
      screen.start();
      await android([const ScreenShareStarted(), _picture(1)]);
      await takeNote(1, 'A chat');

      screen.onCallReady();
      final atOnce = [...voice.screenReports];
      isAnswering = false;
      screen.catchUp();

      expect(atOnce, const [ScreenShared()]);
      expect(voice.screenReports, const [
        ScreenShared(),
        ScreenDescribed('A chat'),
      ]);
    });

    test('should be told once that an earlier note is out of date', () async {
      await share();
      await android([_picture(1)]);
      await takeNote(1, 'A chat');

      await android([
        const ScreenChanged(),
        _picture(2),
        const ScreenChanged(),
        const ScreenUnseen(ScreenObstacle.blocked),
      ]);

      expect(voice.screenReports.skip(2), const [
        ScreenMovedOn(),
        ScreenOutOfSight(ScreenObstacle.blocked),
      ]);
    });

    test('should wait for the call and leave out what has passed', () async {
      screen.start();
      await android([const ScreenShareStarted(), _picture(1)]);
      await takeNote(1, 'A chat');
      await android([const ScreenChanged(), _picture(2)]);
      await takeNote(2, 'A map');

      screen.onCallReady();

      expect(voice.screenReports, const [
        ScreenShared(),
        ScreenDescribed('A map'),
      ]);
    });

    test('should include that the user said no', () async {
      screen
        ..onCallReady()
        ..start();

      await android(const [_declined]);

      expect(voice.screenReports, const [ScreenNotShared()]);
    });
  });

  group('A phone call', () {
    test('should leave one note of what is there afterwards', () async {
      await share();
      await android([_picture(1)]);
      await takeNote(1, 'A chat.');
      screen.setOnHold(isOnHold: true);
      await android([
        const ScreenChanged(),
        _picture(2),
        const ScreenChanged(),
        _picture(3),
      ]);
      final before = voice.screenReports.length;

      screen.setOnHold(isOnHold: false);
      await pumpEventQueue();
      await takeNote(3, 'A map.');

      expect(reader.notes.keys, [1, 3]);
      expect(voice.screenReports.skip(before), const [
        ScreenMovedOn(),
        ScreenDescribed('A map.'),
      ]);
    });

    test('should leave nothing when the screen is as before', () async {
      await share();

      screen
        ..setOnHold(isOnHold: true)
        ..setOnHold(isOnHold: false);

      expect(voice.screenReports, const [ScreenShared()]);
    });

    test('should send no picture for a question', () async {
      await share();
      screen.setOnHold(isOnHold: true);

      final answer = await screen.answer(_question, needsScreen: false);

      expect(answer, const ForHermes());
      expect(reader.questions, isEmpty);
    });
  });

  group('A question about the screen', () {
    test('should be answered from what the screen shows right now', () async {
      await share();
      await android([_picture(1)]);
      phone.onLook = () async => _picture(2);
      reader.reply = () async => 'At 14:31.';

      final answer = await screen.answer(_question, needsScreen: false);

      expect(answer, const SeenOnScreen('At 14:31.'));
      expect(reader.questions, [(_question, 2)]);
    });

    test('should go to Hermes when nothing is shared', () async {
      final answer = await screen.answer(_question, needsScreen: false);

      expect(answer, const ForHermes());
    });

    test('should go to Hermes when there is nothing to see', () async {
      await share();
      phone.onLook = () async => const ScreenUnseen(ScreenObstacle.blocked);

      final answer = await screen.answer(_question, needsScreen: false);

      expect(answer, const ForHermes());
      expect(reader.questions, isEmpty);
    });

    test('should go to Hermes when sharing ends meanwhile', () async {
      await share();
      phone.onLook = () async => _picture(1);
      reader.reply = () => Completer<String?>().future;
      final answer = screen.answer(_question, needsScreen: false);
      await pumpEventQueue();

      screen.stop();

      expect(await answer, const ForHermes());
    });
  });

  group('A question the voice wants to see the screen for', () {
    Future<LookAnswer> ask() => screen.answer(_question, needsScreen: true);

    test('should be answered once the user shares it', () async {
      phone.onLook = () async => _picture(1);
      reader.reply = () async => 'At 14:31.';

      final answer = ask();
      final asked = screen.state;
      await android(const [ScreenShareStarted()]);

      expect(asked, const AskingToShare());
      expect(await answer, const SeenOnScreen('At 14:31.'));
    });

    test('should be over when the user says no', () async {
      final answer = ask();

      await android(const [_declined]);

      expect(await answer, const NotShown());
    });

    test('should go to Hermes when the phone cannot share', () async {
      final answer = ask();

      await android(const [ScreenShareRefused(ScreenShareRefusal.unavailable)]);

      expect(await answer, const ForHermes());
    });

    for (final problem in const [
      LookProblem.usedUp,
      LookProblem.notSignedIn,
      LookProblem.pluginTooOld,
    ]) {
      test('should go to Hermes after ${problem.name}', () async {
        await share();
        phone.onLook = () async => _picture(1);
        reader.reply = () async => throw LookFailure(problem);
        await screen.answer(_question, needsScreen: false);

        expect(await ask(), const ForHermes());
        expect(phone.asks, 1);
      });
    }

    test('should bring up Android again after a passing problem', () async {
      await share();
      await android(const [ScreenShareEnded(ScreenShareEnding.screenshot)]);

      unawaited(ask());

      expect((screen.state, phone.asks), (const AskingToShare(), 2));
    });

    test('should not bring up Android a third time', () async {
      for (var i = 0; i < 2; i++) {
        unawaited(ask());
        await android(const [_declined]);
      }

      screen.startForVoice();
      final answer = await ask();
      final asksForVoice = phone.asks;
      screen.start();

      expect(answer, const NotShown());
      expect((asksForVoice, phone.asks), (2, 3));
    });
  });

  group('Looks', () {
    test('should pause for notes, but not for questions', () async {
      await share();
      reader.reply = () async => 'At 14:31.';
      phone.onLook = () async => _picture(0);
      for (var i = 1; i <= 14; i++) {
        await android([const ScreenChanged(), _picture(i)]);
        if (reader.notes.containsKey(i)) await takeNote(i, 'Screen $i');
      }
      final before = reader.notes.keys.toList();

      final answer = await screen.answer(_question, needsScreen: false);
      timers.elapse(const Duration(minutes: 1));
      await pumpEventQueue();

      expect(before, [for (var i = 1; i <= 12; i++) i]);
      expect(answer, const SeenOnScreen('At 14:31.'));
      expect(reader.notes.keys.skip(12), [14]);
    });

    for (final (problem, reason) in const [
      (LookProblem.notSignedIn, SharingProblem.notSignedIn),
      (LookProblem.usedUp, SharingProblem.usedUp),
      (LookProblem.pluginTooOld, SharingProblem.pluginTooOld),
    ]) {
      test('should end sharing for good with ${problem.name}', () async {
        await share();
        await android([_picture(1)]);

        reader.notes[1]!.completeError(LookFailure(problem));
        await pumpEventQueue();

        expect(screen.state, NotSharing(problem: reason));
        expect(phone.isShared, false);
        expect(problems, [reason]);
        expect(voice.screenReports.last, const ScreenNoLongerShared());
      });
    }

    test('should end sharing when a question fails for good', () async {
      await share();
      phone.onLook = () async => _picture(1);
      reader.reply = () async => throw const LookFailure(LookProblem.usedUp);

      await screen.answer(_question, needsScreen: false);

      expect(screen.state, const NotSharing(problem: SharingProblem.usedUp));
    });

    test('should go on after one that failed by chance', () async {
      await share();
      await android([_picture(1)]);
      reader.notes[1]!.completeError(const LookFailure(LookProblem.tooSlow));
      await pumpEventQueue();

      await android([const ScreenChanged(), _picture(2)]);
      await takeNote(2, 'A map');

      expect(voice.screenReports, const [
        ScreenShared(),
        ScreenDescribed('A map'),
      ]);
    });
  });
}
