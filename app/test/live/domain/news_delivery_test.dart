import 'dart:async';

import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/news_delivery.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_telling_judge.dart';
import 'fake_timers.dart';
import 'fake_voice_call.dart';

const _table = News(
  id: 'table',
  kind: NewsKind.result,
  text: 'Canto da Vila has a table for two at 8:15.',
  request: 'Find a table for two tonight',
);
const _tableTold = 'Canto da Vila has a table for two at eight fifteen.';
const _parcel = News(
  id: 'parcel',
  kind: NewsKind.result,
  text: "The parcel is at the neighbour's, on the second floor.",
  request: 'Has my parcel arrived?',
);
const _parcelTold = 'Your parcel is with your neighbour on the second floor.';
const _backup = News(
  id: 'backup',
  kind: NewsKind.unrequested,
  text: 'The nightly backup finished without errors.',
);
const _backupTold = 'By the way, the nightly backup finished without errors.';
const _terrace = News(
  id: 'terrace',
  kind: NewsKind.result,
  text:
      'Canto da Vila has a table for two at 8:15. It is on the terrace, six '
      "minutes on foot. They hold it until 7 o'clock and need a phone number.",
  request: 'Find a table for two tonight',
);
const _question = News(
  id: 'call-them',
  kind: NewsKind.question,
  text: 'Should I try calling Canto da Vila instead?',
  request: 'Find a table for two tonight',
);
const _approval = News.approval(
  id: 'pay-deposit',
  request: 'Find a table for two tonight',
);

Telling _telling(News news, {TellingReason reason = TellingReason.isNew}) =>
    Telling(
      kind: news.kind,
      text: news.text,
      request: news.request,
      reason: reason,
    );

NewsReport _told(News news) => (newsId: news.id, outcome: NewsOutcome.told);

NewsReport _unread(News news) =>
    (newsId: news.id, outcome: NewsOutcome.leftUnread);

const _step = Duration(milliseconds: 100);
const _loud = 0.2;

final class _Conversation {
  new() {
    delivery.reports.listen(reports.add, onDone: () => isClosed = true);
  }

  final voice = FakeVoiceCall();
  final judge = FakeTellingJudge();
  final timers = FakeTimers();
  late final call = LiveCall(
    voice: voice,
    quietTime: null,
    startTimer: timers.start,
  );
  late final delivery = NewsDelivery(
    call: call,
    voice: voice,
    judge: judge,
    startTimer: timers.start,
  );
  final reports = <NewsReport>[];
  bool isClosed = false;
  int _turns = 0;

  List<Telling> get tellings => voice.tellings;

  Future<void> start() async {
    call.start();
    await emit([const CallReady()]);
  }

  Future<void> emit(List<VoiceEvent> events) async {
    events.forEach(voice.emit);
    await pumpEventQueue();
  }

  Future<void> pass(Duration time, {double microphone = 0}) async {
    for (var passed = Duration.zero; passed < time; passed += _step) {
      voice.hearMicrophone(microphone);
      timers.elapse(_step);
    }
    await pumpEventQueue();
  }

  Future<void> giveNext() => pass(const Duration(seconds: 1));

  Future<void> staySilentUntilSkipped() => pass(const Duration(seconds: 7));

  Future<String> voiceBegins(String text) async {
    final turnId = 'turn-${_turns++}';
    await emit([
      const VoiceStartedSpeaking(),
      VoiceSaid(turnId: turnId, text: text, turn: VoiceTurn.ongoing),
    ]);
    return turnId;
  }

  Future<void> voiceSays(String text) async {
    final turnId = await voiceBegins(text);
    await emit([
      VoiceSaid(turnId: turnId, text: text, turn: VoiceTurn.finished),
      const VoiceStoppedSpeaking(),
    ]);
  }

  Future<void> voiceIsCutOff(String text, {required String byUser}) async {
    final turnId = await voiceBegins(text);
    await emit([
      const UserStartedSpeaking(),
      VoiceSaid(turnId: turnId, text: text, turn: VoiceTurn.cutOff),
      const VoiceStoppedSpeaking(),
      UserSaid(turnId: 'interruption', text: byUser, isFinal: false),
    ]);
  }

  Future<void> userSays(String text) => emit([
    const UserStartedSpeaking(),
    UserSaid(turnId: 'user-${_turns++}', text: text, isFinal: false),
  ]);
}

void main() {
  late _Conversation conversation;
  late NewsDelivery delivery;

  setUp(() async {
    conversation = _Conversation();
    delivery = conversation.delivery;
    await conversation.start();
  });

  group('Telling a result', () {
    test('should tell a result for the request it belongs to', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.voiceSays(_tableTold);

      expect(conversation.tellings, [_telling(_table)]);
      expect(conversation.reports, [_told(_table)]);
    });

    test('should tell a result after a long silence', () async {
      await conversation.pass(const Duration(minutes: 2));

      delivery.add(_table);
      await conversation.giveNext();

      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should tell a failure, a question and news alike', () async {
      const failure = News(
        id: 'failure',
        kind: NewsKind.failure,
        text: 'The booking site did not answer. Nothing was booked.',
        request: 'Find a table for two tonight',
      );
      delivery
        ..add(failure)
        ..add(_question)
        ..add(_backup);

      await conversation.giveNext();
      await conversation.voiceSays('The booking site didn’t answer, sorry.');
      await conversation.giveNext();
      await conversation.voiceSays('Should I try calling Canto da Vila?');
      await conversation.giveNext();
      await conversation.voiceSays(_backupTold);

      expect(conversation.tellings, [
        _telling(failure),
        _telling(_question),
        _telling(_backup),
      ]);
      expect(conversation.reports, [
        _told(failure),
        _told(_question),
        _told(_backup),
      ]);
    });

    test('should only say that an approval is waiting', () async {
      delivery.add(_approval);
      await conversation.giveNext();
      await conversation.voiceSays('Hermes is waiting for your tap.');

      expect(conversation.tellings, const [
        Telling(
          kind: NewsKind.approval,
          text: '',
          request: 'Find a table for two tonight',
        ),
      ]);
      expect(conversation.reports, [_told(_approval)]);
    });

    test('should tell the same news once when it arrives twice', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.voiceSays(_tableTold);

      delivery.add(_table);
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [_telling(_table)]);
      expect(conversation.reports, [_told(_table)]);
    });
  });

  group('Several results', () {
    test('should tell three results at once one after the other', () async {
      delivery
        ..add(_table)
        ..add(_parcel)
        ..add(_backup);

      await conversation.giveNext();
      expect(conversation.tellings, [_telling(_table)]);

      await conversation.voiceSays(_tableTold);
      await conversation.giveNext();
      expect(conversation.tellings, [_telling(_table), _telling(_parcel)]);

      await conversation.voiceSays(_parcelTold);
      await conversation.giveNext();
      await conversation.voiceSays(_backupTold);

      expect(conversation.tellings, [
        _telling(_table),
        _telling(_parcel),
        _telling(_backup),
      ]);
      expect(conversation.reports, [
        _told(_table),
        _told(_parcel),
        _told(_backup),
      ]);
    });

    test(
      'should tell the later request first when it finishes first',
      () async {
        const tableRequest = RequestHandedOver(id: '1', text: 'Find a table');
        const parcelRequest = RequestHandedOver(id: '2', text: 'My parcel?');
        await conversation.emit([tableRequest, parcelRequest]);

        delivery.add(_parcel);
        conversation.call.requestFinished('2');
        await conversation.giveNext();
        await conversation.voiceSays(_parcelTold);
        await conversation.pass(const Duration(seconds: 20));
        delivery.add(_table);
        conversation.call.requestFinished('1');
        await conversation.giveNext();
        await conversation.voiceSays(_tableTold);

        expect(conversation.tellings, [_telling(_parcel), _telling(_table)]);
        expect(conversation.reports, [_told(_parcel), _told(_table)]);
      },
    );

    test('should hold a result that arrives during a telling', () async {
      delivery.add(_table);
      await conversation.giveNext();
      final turnId = await conversation.voiceBegins('Canto da Vila has');
      delivery.add(_parcel);
      await conversation.pass(const Duration(seconds: 3));
      expect(conversation.tellings, [_telling(_table)]);

      await conversation.emit([
        VoiceSaid(turnId: turnId, text: _tableTold, turn: VoiceTurn.finished),
        const VoiceStoppedSpeaking(),
      ]);
      await conversation.giveNext();

      expect(conversation.tellings, [_telling(_table), _telling(_parcel)]);
      expect(conversation.reports, [_told(_table)]);
    });
  });

  group('Waiting for a gap', () {
    test('should wait until the call is ready', () async {
      final starting = _Conversation();
      starting.delivery.add(_table);
      starting.call.start();
      await starting.pass(const Duration(seconds: 5));
      expect(starting.tellings, isEmpty);

      await starting.emit([const CallReady()]);
      await starting.giveNext();

      expect(starting.tellings, [_telling(_table)]);
    });

    test('should wait while the voice talks', () async {
      await conversation.voiceBegins('A fox found a silver key');
      delivery.add(_table);
      await conversation.pass(const Duration(seconds: 30));
      expect(conversation.tellings, isEmpty);

      await conversation.emit([const VoiceStoppedSpeaking()]);
      await conversation.giveNext();

      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should notice the user before their words are recognized', () async {
      delivery.add(_table);
      await conversation.pass(
        const Duration(milliseconds: 500),
        microphone: _loud,
      );

      await conversation.pass(const Duration(seconds: 2));

      expect(conversation.tellings, isEmpty);
    });

    test('should leave the voice time to answer the user', () async {
      await conversation.userSays('How are you today?');
      delivery.add(_table);
      await conversation.pass(const Duration(seconds: 2));
      await conversation.voiceSays('I’m doing well.');
      expect(conversation.tellings, isEmpty);

      await conversation.giveNext();

      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should not wait for the end of a turn nobody answered', () async {
      await conversation.userSays('Okay.');
      delivery.add(_table);

      await conversation.pass(const Duration(seconds: 4));

      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should wait as long as the user keeps talking', () async {
      delivery.add(_table);
      for (var word = 1; word <= 20; word++) {
        await conversation.emit([
          UserSaid(turnId: 'story', text: 'word ' * word, isFinal: false),
        ]);
        await conversation.pass(
          const Duration(milliseconds: 500),
          microphone: _loud,
        );
      }

      expect(conversation.tellings, isEmpty);
    });

    test('should tell a result in a place that is never quiet', () async {
      delivery.add(_table);

      await conversation.pass(const Duration(seconds: 5), microphone: _loud);

      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should tell a result while someone types', () async {
      delivery.add(_table);

      for (var key = 0; key < 20; key++) {
        await conversation.pass(_step, microphone: _loud);
        await conversation.pass(_step * 2);
      }

      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should trust the microphone again after noise', () async {
      await conversation.pass(const Duration(seconds: 5), microphone: _loud);
      await conversation.userSays('How are you today?');
      await conversation.voiceSays('I’m doing well.');
      await conversation.pass(const Duration(seconds: 5));
      delivery.add(_table);
      await conversation.pass(
        const Duration(milliseconds: 500),
        microphone: _loud,
      );

      await conversation.pass(const Duration(seconds: 2));

      expect(conversation.tellings, isEmpty);
    });

    test('should not wait for words the voice is answering already', () async {
      final turnId = await conversation.voiceBegins('That sounds');
      await conversation.emit([
        const UserSaid(turnId: 'story', text: 'I like it.', isFinal: false),
        VoiceSaid(
          turnId: turnId,
          text: 'That sounds lovely.',
          turn: VoiceTurn.finished,
        ),
        const VoiceStoppedSpeaking(),
      ]);
      delivery.add(_table);

      await conversation.giveNext();

      expect(conversation.tellings, [_telling(_table)]);
    });
  });

  group('Whether it is telling', () {
    test('should be so from giving the news until it was told', () async {
      delivery.add(_table);
      final whileWaiting = delivery.isTelling;
      await conversation.giveNext();
      final onceGiven = delivery.isTelling;
      await conversation.voiceSays(_tableTold);

      expect(
        (whileWaiting, onceGiven, delivery.isTelling),
        (false, true, false),
      );
    });

    test('should be over once the user cuts it off', () async {
      delivery.add(_table);
      await conversation.giveNext();

      await conversation.voiceIsCutOff('Canto da Vila', byUser: 'Stop.');

      expect(delivery.isTelling, isFalse);
    });
  });

  group('On hold', () {
    Future<void> holdFor(Duration time) async {
      await conversation.call.setOnHold(onHold: true);
      await conversation.pass(time);
      await conversation.call.setOnHold(onHold: false);
      await pumpEventQueue();
    }

    test('should keep a result until the user can hear it', () async {
      await conversation.call.setOnHold(onHold: true);
      delivery.add(_table);
      await conversation.pass(const Duration(minutes: 5));
      final toldOnHold = [...conversation.tellings];

      await conversation.call.setOnHold(onHold: false);
      await pumpEventQueue();
      await conversation.giveNext();

      expect(toldOnHold, isEmpty);
      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should tell a result again when the hold swallowed it', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.call.setOnHold(onHold: true);
      await pumpEventQueue();
      await conversation.voiceSays(_tableTold);
      final reportedOnHold = [...conversation.reports];

      await holdFor(const Duration(minutes: 5));
      await conversation.pass(const Duration(seconds: 4));
      await conversation.voiceSays(_tableTold);

      expect(reportedOnHold, isEmpty);
      expect(conversation.tellings, [_telling(_table), _telling(_table)]);
      expect(conversation.reports, [_told(_table)]);
    });

    test('should not tell again what was withdrawn meanwhile', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.call.setOnHold(onHold: true);
      await pumpEventQueue();
      delivery.withdraw(_table.id);

      await holdFor(const Duration(minutes: 5));
      await conversation.pass(const Duration(seconds: 10));

      expect(conversation.tellings, [_telling(_table)]);
      expect(conversation.reports, isEmpty);
    });
  });

  group('Progress', () {
    test('should pass on a note at once while a result is told', () async {
      delivery
        ..add(_table)
        ..add(_parcel);
      await conversation.giveNext();
      await conversation.voiceBegins('Canto da Vila has');

      delivery.note('Checked Casa Lisboa, which is full.');

      expect(conversation.voice.notes, ['Checked Casa Lisboa, which is full.']);
      expect(conversation.tellings, [_telling(_table)]);
    });

    test('should neither tell nor report a note', () async {
      delivery.note('Now asking Canto da Vila.');

      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, isEmpty);
      expect(conversation.reports, isEmpty);
    });

    test('should keep notes in order until the call is ready', () async {
      final starting = _Conversation();
      starting.call.start();
      starting.delivery
        ..note('Checked Casa Lisboa.')
        ..note('Now asking Canto da Vila.');
      expect(starting.voice.notes, isEmpty);

      await starting.emit([const CallReady()]);

      expect(starting.voice.notes, [
        'Checked Casa Lisboa.',
        'Now asking Canto da Vila.',
      ]);
    });
  });

  group('Skipped', () {
    test('should ask again and stop once it was told', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.voiceSays(_tableTold);
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [
        _telling(_table),
        _telling(_table, reason: TellingReason.wasSkipped),
      ]);
      expect(conversation.reports, [_told(_table)]);
    });

    test('should leave a result unread and go on with the next', () async {
      delivery
        ..add(_table)
        ..add(_parcel);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();
      await conversation.voiceSays(_parcelTold);

      expect(conversation.tellings, [
        _telling(_table),
        _telling(_table, reason: TellingReason.wasSkipped),
        _telling(_parcel),
      ]);
      expect(conversation.reports, [_unread(_table), _told(_parcel)]);
    });

    test('should not count the time in which the user talks', () async {
      delivery.add(_table);
      await conversation.giveNext();
      for (var word = 1; word <= 20; word++) {
        await conversation.userSays('word ' * word);
        await conversation.pass(const Duration(milliseconds: 500));
      }
      conversation.judge.verdict = true;
      await conversation.voiceSays('Sounds lovely. And $_tableTold');

      expect(conversation.tellings, [_telling(_table)]);
      expect(conversation.reports, [_told(_table)]);
    });

    test('should report a result the voice brings up later', () async {
      delivery.add(_backup);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();
      expect(conversation.reports, [_unread(_backup)]);

      await conversation.userSays('Hi there, how are you?');
      await conversation.voiceSays('I’m doing well. $_backupTold');

      expect(conversation.reports, [_unread(_backup), _told(_backup)]);
    });

    test('should not mistake an earlier result for the current one', () async {
      delivery
        ..add(_backup)
        ..add(_table);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();
      expect(conversation.tellings.last, _telling(_table));

      await conversation.voiceSays(_backupTold);

      expect(conversation.reports, [_unread(_backup), _told(_backup)]);

      await conversation.staySilentUntilSkipped();
      expect(
        conversation.tellings.last,
        _telling(_table, reason: TellingReason.wasSkipped),
      );
    });
  });

  group('Something else said', () {
    const moved = News(
      id: 'moved',
      kind: NewsKind.result,
      text: 'Canto da Vila moved the table to 8:45.',
      request: 'Find a table for two tonight',
    );

    test('should not take a shared name for an unread result', () async {
      delivery
        ..add(_table)
        ..add(moved);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();

      await conversation.voiceSays(
        'Canto da Vila moved the table to eight forty-five.',
      );
      await conversation.voiceSays('So Canto da Vila has moved your table.');

      expect(conversation.reports, [_unread(_table), _told(moved)]);
    });

    test('should notice an unread result that shares a name', () async {
      const closed = News(
        id: 'closed',
        kind: NewsKind.result,
        text: 'Canto da Vila is closed on Mondays.',
      );
      delivery
        ..add(_table)
        ..add(closed);
      await conversation.giveNext();
      await conversation.voiceSays(_tableTold);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();

      await conversation.voiceSays('Canto da Vila is closed on Mondays.');

      expect(conversation.reports, [
        _told(_table),
        _unread(closed),
        _told(closed),
      ]);
    });

    test('should not count an unread result that is cut off', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();

      await conversation.voiceIsCutOff('Canto da Vila has—', byUser: 'Wait.');

      expect(conversation.reports, [_unread(_table)]);
    });

    test('should ask again when the voice only answers small talk', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.userSays('How do I say thank you in Portuguese?');
      await conversation.voiceSays('You say obrigado.');
      expect(conversation.reports, isEmpty);

      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [
        _telling(_table),
        _telling(_table, reason: TellingReason.wasSkipped),
      ]);
    });

    test('should ask again without waiting for a long silence', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.userSays('How are you?');
      await conversation.voiceSays('I’m doing well.');

      await conversation.pass(const Duration(seconds: 4));

      expect(conversation.tellings, [
        _telling(_table),
        _telling(_table, reason: TellingReason.wasSkipped),
      ]);
    });

    test('should not trust one shared word in silence', () async {
      const weekend = News(
        id: 'weekend',
        kind: NewsKind.result,
        text:
            'For dinner there is a table at Buraco. The weather looks dry with '
            'light wind. The return train leaves on Sunday evening.',
      );
      delivery.add(weekend);
      await conversation.giveNext();

      await conversation.voiceSays('Still looking for a table tonight.');

      expect(conversation.reports, isEmpty);
    });

    test('should not take the late end of an older turn for it', () async {
      final turnId = await conversation.voiceBegins('I’m on it.');
      await conversation.emit([const VoiceStoppedSpeaking()]);
      delivery.add(_approval);
      await conversation.giveNext();

      await conversation.emit([
        VoiceSaid(turnId: turnId, text: 'I’m on it.', turn: VoiceTurn.finished),
      ]);

      expect(conversation.tellings, hasLength(1));
      expect(conversation.reports, isEmpty);
    });

    test('should not count a reminder of an earlier question', () async {
      const phone = News(
        id: 'phone',
        kind: NewsKind.question,
        text: 'Canto da Vila needs a phone number for the booking.',
      );
      const held = News(
        id: 'held',
        kind: NewsKind.result,
        text: "The table at Canto da Vila is now held until 7 o'clock.",
      );
      delivery
        ..add(phone)
        ..add(held);
      await conversation.giveNext();
      await conversation.voiceSays('Canto da Vila needs a phone number.');
      await conversation.giveNext();

      await conversation.voiceSays(
        'I still need a phone number to book Canto da Vila.',
      );

      expect(conversation.reports, [_told(phone)]);
    });

    test(
      'should trust the voice in silence when nothing can be compared',
      () async {
        const done = News(id: 'done', kind: NewsKind.result, text: '👍');
        delivery.add(done);
        await conversation.giveNext();

        await conversation.voiceSays('It’s done.');

        expect(conversation.reports, [_told(done)]);
      },
    );

    test('should trust the voice in a language without spaces', () async {
      const ramen = News(
        id: 'ramen',
        kind: NewsKind.result,
        text: '東京ラーメンに席があります。八時半から入れます。',
        request: '今夜の席を探して',
      );
      delivery.add(ramen);
      await conversation.giveNext();

      await conversation.voiceSays('八時半に東京ラーメンの席が取れます。');

      expect(conversation.reports, [_told(ramen)]);
    });

    test('should not trust the voice when it tells an older result', () async {
      const done = News(id: 'done', kind: NewsKind.result, text: '👍');
      delivery
        ..add(_backup)
        ..add(done);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();
      expect(conversation.tellings.last, _telling(done));

      await conversation.voiceSays(_backupTold);

      expect(conversation.reports, [_unread(_backup), _told(_backup)]);
    });
  });

  group('Cut off', () {
    test('should have the voice finish what was cut off early', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a terrace table—',
        byUser: 'Wait, hold on a second.',
      );
      await conversation.pass(const Duration(seconds: 2));
      expect(conversation.tellings, [_telling(_terrace)]);

      await conversation.pass(const Duration(seconds: 2));
      conversation.judge.verdict = true;
      await conversation.voiceSays(
        'It’s a six-minute walk. They’ll hold it until seven, and they need a '
        'phone number.',
      );

      expect(conversation.tellings, [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasCutOff),
      ]);
      expect(conversation.reports, [_told(_terrace)]);
    });

    test('should not count small talk as the rest of a telling', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.voiceIsCutOff('Canto da Vila has—', byUser: 'Thanks.');
      await conversation.voiceSays('You’re welcome.');
      await conversation.pass(const Duration(seconds: 4));

      expect(conversation.tellings, [
        _telling(_table),
        _telling(_table, reason: TellingReason.wasCutOff),
      ]);
      expect(conversation.reports, isEmpty);
    });

    test('should count a telling that the user answers quickly', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      const told =
          'Canto da Vila has a table on the terrace, six minutes on foot. '
          'They’ll hold it until seven and need a phone number.';
      conversation.judge.verdict = true;
      final turnId = await conversation.voiceBegins(told);
      await conversation.emit([
        const UserStartedSpeaking(),
        VoiceSaid(turnId: turnId, text: told, turn: VoiceTurn.finished),
        const VoiceStoppedSpeaking(),
      ]);

      expect(conversation.reports, [_told(_terrace)]);
    });

    test('should leave a result unread when a fact stays missing', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a terrace table for two, about six—',
        byUser: 'Wait, hold on a second.',
      );
      await conversation.pass(const Duration(seconds: 4));
      await conversation.voiceSays(
        'They’ll hold it until seven, and they need a phone number.',
      );
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasCutOff),
      ]);
      expect(conversation.reports, [_unread(_terrace)]);
    });

    test('should have the voice finish an approval', () async {
      delivery.add(_approval);
      await conversation.giveNext();
      await conversation.voiceIsCutOff('Hermes needs', byUser: 'One moment.');
      await conversation.voiceSays('Sure.');
      await conversation.voiceSays('Take your time.');
      expect(conversation.reports, isEmpty);

      await conversation.pass(const Duration(seconds: 4));
      await conversation.voiceSays('Please look at the buttons.');
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, hasLength(2));
      expect(conversation.reports, [_unread(_approval)]);
    });

    test('should not repeat what the voice finishes by itself', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a terrace table for two at eight fifteen, six '
        'minutes',
        byUser: 'Okay, thanks.',
      );
      conversation.judge.verdict = true;
      await conversation.voiceSays(
        'They’ll hold it until seven, and they need a phone number.',
      );
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [_telling(_terrace)]);
      expect(conversation.reports, [_told(_terrace)]);
    });

    test('should notice an interruption between two sentences', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      final turnId = await conversation.voiceBegins('Canto da Vila has');
      await conversation.emit([
        const UserStartedSpeaking(),
        VoiceSaid(
          turnId: turnId,
          text: 'Canto da Vila has a table at eight fifteen.',
          turn: VoiceTurn.finished,
        ),
        const VoiceStoppedSpeaking(),
      ]);
      await conversation.pass(const Duration(seconds: 4));

      expect(
        conversation.tellings.last,
        _telling(_terrace, reason: TellingReason.wasCutOff),
      );
    });

    test('should ask once more when the voice keeps holding on', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a terrace table—',
        byUser: 'Wait, hold on a second.',
      );
      await conversation.pass(const Duration(seconds: 4));
      await conversation.staySilentUntilSkipped();
      conversation.judge.verdict = true;
      await conversation.voiceSays(
        'It’s six minutes on foot, held until seven, and they need a number.',
      );

      expect(conversation.tellings, [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasCutOff),
        _telling(_terrace, reason: TellingReason.wasSkipped),
      ]);
      expect(conversation.reports, [_told(_terrace)]);
    });

    test(
      'should leave a result unread that the voice never finishes',
      () async {
        delivery
          ..add(_terrace)
          ..add(_parcel);
        await conversation.giveNext();
        await conversation.voiceIsCutOff(
          'Canto da Vila has a terrace table—',
          byUser: 'Wait, hold on a second.',
        );
        await conversation.pass(const Duration(seconds: 4));
        await conversation.staySilentUntilSkipped();
        await conversation.staySilentUntilSkipped();
        await conversation.giveNext();

        expect(conversation.tellings, [
          _telling(_terrace),
          _telling(_terrace, reason: TellingReason.wasCutOff),
          _telling(_terrace, reason: TellingReason.wasSkipped),
          _telling(_parcel),
        ]);
        expect(conversation.reports, [_unread(_terrace)]);
      },
    );

    test('should use each way of asking again only once', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a terrace table—',
        byUser: 'Wait, hold on a second.',
      );
      await conversation.pass(const Duration(seconds: 4));
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasSkipped),
        _telling(_terrace, reason: TellingReason.wasCutOff),
      ]);
      expect(conversation.reports, [_unread(_terrace)]);
    });

    test('should leave a result unread when cut off twice', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a',
        byUser: 'Not now.',
      );
      await conversation.pass(const Duration(seconds: 4));
      await conversation.voiceIsCutOff('The terrace', byUser: 'Later, please.');
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasCutOff),
      ]);
      expect(conversation.reports, [_unread(_terrace)]);
    });

    group('while the voice finishes', () {
      setUp(() async {
        delivery.add(_terrace);
        await conversation.giveNext();
        await conversation.voiceIsCutOff(
          'Canto da Vila has a',
          byUser: 'Wait, hold on a second.',
        );
        await conversation.pass(const Duration(seconds: 4));
      });

      final finishing = [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasCutOff),
      ];

      test('should stop asking before it gets to the result', () async {
        await conversation.voiceIsCutOff('Sure, it’s—', byUser: 'Later.');
        await conversation.staySilentUntilSkipped();

        expect(conversation.tellings, finishing);
        expect(conversation.reports, [_unread(_terrace)]);
      });

      test('should stop asking when it is cut off in a late turn', () async {
        await conversation.userSays('Later.');
        final turnId = await conversation.voiceBegins('Sure, it’s');
        await conversation.emit([
          VoiceSaid(turnId: turnId, text: 'Sure, it’s', turn: VoiceTurn.cutOff),
          const VoiceStoppedSpeaking(),
        ]);
        await conversation.staySilentUntilSkipped();

        expect(conversation.tellings, finishing);
        expect(conversation.reports, [_unread(_terrace)]);
      });

      test('should stop asking before it has said a word', () async {
        await conversation.emit([const VoiceStartedSpeaking()]);
        await conversation.userSays('Later.');
        await conversation.emit([const VoiceStoppedSpeaking()]);
        await conversation.staySilentUntilSkipped();

        expect(conversation.tellings, finishing);
        expect(conversation.reports, [_unread(_terrace)]);
      });

      test('should ask again when it only answers the user', () async {
        await conversation.userSays('Okay, go on.');
        await conversation.voiceSays('Sure.');
        await conversation.pass(const Duration(seconds: 4));

        expect(conversation.tellings, [
          ...finishing,
          _telling(_terrace, reason: TellingReason.wasSkipped),
        ]);
      });
    });

    test('should ask again when the first try had no word yet', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.emit([const VoiceStartedSpeaking()]);
      await conversation.userSays('One moment.');
      await conversation.emit([const VoiceStoppedSpeaking()]);
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasSkipped),
      ]);
    });

    test('should ask again when only an answer was cut off', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.userSays('How are you?');
      await conversation.voiceIsCutOff('I’m doing', byUser: 'Never mind.');
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [
        _telling(_table),
        _telling(_table, reason: TellingReason.wasSkipped),
      ]);
    });
  });

  group('Checking what was heard', () {
    Future<void> interrupt(News news) async {
      delivery.add(news);
      await conversation.giveNext();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a—',
        byUser: 'Wait, hold on.',
      );
    }

    test(
      'should give the judge the request and all that was said since',
      () async {
        await conversation.voiceSays('I’m on it.');
        await interrupt(_terrace);
        await conversation.voiceSays('Sure.');

        const request = (
          isUser: true,
          text: 'Find a table for two tonight',
          isCutOff: false,
        );
        const cutOff = (
          isUser: false,
          text: 'Canto da Vila has a—',
          isCutOff: true,
        );
        const user = (isUser: true, text: 'Wait, hold on.', isCutOff: false);
        const answer = (isUser: false, text: 'Sure.', isCutOff: false);
        expect(
          [for (final judged in conversation.judge.judged) judged.said],
          [
            [request, cutOff],
            [request, cutOff, user, answer],
          ],
        );
      },
    );

    test('should recognize a result in another language', () async {
      conversation.judge.verdict = true;
      delivery.add(_parcel);
      await conversation.giveNext();
      await conversation.voiceSays('Dein Paket liegt beim Nachbarn.');
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [_telling(_parcel)]);
      expect(conversation.reports, [_told(_parcel)]);
    });

    test('should not need the judge for words it recognizes', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.voiceSays(_tableTold);

      expect(conversation.judge.judged, isEmpty);
    });

    test('should give the judge a long result only in part', () async {
      final report = News(
        id: 'report',
        kind: NewsKind.result,
        text: 'Trains run again. ${'They stop. ' * 1000}Buy tickets early.',
      );
      await interrupt(report);

      final (:text, :isSummary, said: _) = conversation.judge.judged.single;
      expect(isSummary, isTrue);
      expect(text, startsWith('Trains run again.'));
      expect(text, endsWith('Buy tickets early.'));
      expect(text.length, 4001);
    });

    test('should take an answer to the user for the result', () async {
      conversation.judge.verdict = true;
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.userSays('And what did you find?');
      await conversation.voiceSays('テーブルが見つかりました。');

      expect(conversation.reports, [_told(_table)]);
    });

    test('should leave a result unread when the judge is too slow', () async {
      final late = Completer<bool?>();
      conversation.judge.verdict = late.future;
      await interrupt(_terrace);
      await conversation.pass(const Duration(seconds: 4));
      late.complete(true);
      await pumpEventQueue();
      conversation.judge.verdict = null;
      await conversation.voiceSays('It’s on the terrace.');
      await conversation.pass(const Duration(seconds: 4));

      expect(conversation.tellings, [
        _telling(_terrace),
        _telling(_terrace, reason: TellingReason.wasCutOff),
      ]);
      expect(conversation.reports, [_unread(_terrace)]);
    });

    test(
      'should not repeat a result that was heard almost to the end',
      () async {
        delivery.add(_table);
        await conversation.giveNext();
        await conversation.voiceIsCutOff(
          'Canto da Vila has a table for two at eight',
          byUser: 'Wait, hold on.',
        );
        await conversation.pass(const Duration(seconds: 4));
        await conversation.staySilentUntilSkipped();

        expect(conversation.tellings, [
          _telling(_table),
          _telling(_table, reason: TellingReason.wasCutOff),
        ]);
        expect(conversation.reports, [_unread(_table)]);
      },
    );

    test('should not ask the judge more than five times', () async {
      delivery.add(_table);
      await conversation.giveNext();
      for (var turn = 0; turn < 8; turn++) {
        await conversation.userSays('How are you?');
        await conversation.voiceSays('I’m doing well.');
      }

      expect(conversation.judge.judged, hasLength(5));
    });

    test('should not cut an emoji of a very long result in half', () async {
      await interrupt(
        News(id: 'party', kind: NewsKind.result, text: 'A${'🎉' * 5000}Z'),
      );

      final half = '🎉' * 1999;
      expect(conversation.judge.judged.single.text, 'A$half ${half}Z');
    });

    test('should not have an approval judged', () async {
      await interrupt(_approval);

      expect(conversation.judge.judged, isEmpty);
    });

    test('should still hear the judge after the user hangs up', () async {
      final verdict = Completer<bool?>();
      conversation.judge.verdict = verdict.future;
      await interrupt(_terrace);

      await conversation.call.hangUp();
      await pumpEventQueue();
      final reportsAtFirst = [...conversation.reports];
      verdict.complete(true);
      await pumpEventQueue();

      expect(reportsAtFirst, isEmpty);
      expect(conversation.reports, [_told(_terrace)]);
      expect(conversation.isClosed, isTrue);
    });

    test('should not wait for the judge forever after the end', () async {
      conversation.judge.verdict = Completer<bool?>().future;
      await interrupt(_terrace);

      await conversation.call.hangUp();
      await conversation.pass(const Duration(seconds: 3));

      expect(conversation.reports, [_unread(_terrace)]);
      expect(conversation.isClosed, isTrue);
    });
  });

  group('Settled elsewhere', () {
    test('should let the voice know that its question was answered', () async {
      delivery.add(_question);
      await conversation.giveNext();
      await conversation.voiceSays(_question.text);

      delivery.withdraw(_question.id);

      expect(conversation.voice.notes, [
        'This question is settled, so do not ask it again: ${_question.text}',
      ]);
    });

    test('should let the voice know that an approval was decided', () async {
      delivery.add(_approval);
      await conversation.giveNext();

      delivery.withdraw(_approval.id);

      expect(
        conversation.voice.notes.single,
        'The user has already dealt with the approval, so do not mention it '
        'again.',
      );
    });

    test('should not mention a question the voice never got', () {
      delivery
        ..add(_question)
        ..withdraw(_question.id);

      expect(conversation.voice.notes, isEmpty);
    });
  });

  group('An approval given while the voice asks for it', () {
    const asking = 'Please look at the buttons on your screen.';
    (bool, LiveLook) heard() =>
        (conversation.voice.isAudible, conversation.call.state.bubble.look);

    test('should cut the voice short, but not what it says next', () async {
      delivery
        ..add(_approval)
        ..add(_table);
      await conversation.giveNext();
      final turnId = await conversation.voiceBegins(asking);
      expect(heard(), (true, LiveLook.talking));

      delivery.withdraw(_approval.id);
      expect(heard(), (false, LiveLook.resultNext));

      await conversation.emit([
        VoiceSaid(turnId: turnId, text: asking, turn: VoiceTurn.finished),
      ]);
      expect(conversation.voice.isAudible, isFalse);
      await conversation.emit([const VoiceStoppedSpeaking()]);
      expect(conversation.voice.isAudible, isTrue);

      await conversation.giveNext();
      await conversation.voiceBegins(_tableTold);
      expect(conversation.tellings, [_telling(_approval), _telling(_table)]);
      expect(heard(), (true, LiveLook.talking));
    });

    test('should keep the voice silent that is about to ask', () async {
      delivery.add(_approval);
      await conversation.giveNext();

      delivery.withdraw(_approval.id);
      await conversation.voiceBegins(asking);

      expect(heard(), (false, LiveLook.listening));
    });

    test('should let the voice be heard again when it never asks', () async {
      delivery.add(_approval);
      await conversation.giveNext();

      delivery.withdraw(_approval.id);
      await conversation.staySilentUntilSkipped();

      expect(conversation.voice.isAudible, isTrue);
    });

    test('should ask aloud once the answer has failed', () async {
      const again = News.approval(id: 'pay-deposit-1');
      delivery.add(_approval);
      await conversation.giveNext();
      final turnId = await conversation.voiceBegins(asking);

      delivery
        ..withdraw(_approval.id)
        ..add(again);
      await conversation.emit([
        VoiceSaid(turnId: turnId, text: asking, turn: VoiceTurn.finished),
        const VoiceStoppedSpeaking(),
      ]);
      await conversation.giveNext();
      await conversation.voiceSays(asking);

      expect(conversation.tellings, [_telling(_approval), _telling(again)]);
      expect(conversation.voice.isAudible, isTrue);
      expect(conversation.reports, [_told(again)]);
    });

    for (final isSpokenOver in [false, true]) {
      test('should not take a result for told that nobody heard, '
          'spoken over: $isSpokenOver', () async {
        delivery.add(_table);
        await conversation.giveNext();
        await conversation.staySilentUntilSkipped();
        await conversation.staySilentUntilSkipped();
        expect(conversation.reports, [_unread(_table)]);
        delivery.add(_approval);
        await conversation.giveNext();
        delivery.withdraw(_approval.id);

        final turnId = await conversation.voiceBegins(_tableTold);
        await conversation.emit([
          if (isSpokenOver) const UserStartedSpeaking(),
          VoiceSaid(turnId: turnId, text: _tableTold, turn: VoiceTurn.finished),
          const VoiceStoppedSpeaking(),
        ]);
        expect(conversation.reports, [_unread(_table)]);

        await conversation.voiceSays(_tableTold);
        expect(conversation.reports, [_unread(_table), _told(_table)]);
      });
    }

    test('should never silence the answer to what the user says', () async {
      delivery.add(_approval);
      await conversation.giveNext();
      delivery.withdraw(_approval.id);

      await conversation.emit([const UserStartedSpeaking()]);

      expect(conversation.voice.isAudible, isTrue);
    });
  });

  group('Withdrawn', () {
    test('should not tell a question that was answered in the chat', () async {
      delivery
        ..add(_question)
        ..add(_approval)
        ..add(_table)
        ..withdraw(_question.id)
        ..withdraw(_approval.id);
      await conversation.giveNext();
      await conversation.voiceSays(_tableTold);

      expect(conversation.tellings, [_telling(_table)]);
      expect(conversation.reports, [_told(_table)]);
    });

    test('should not ask again once the user has read the result', () async {
      delivery
        ..add(_table)
        ..add(_parcel);
      await conversation.giveNext();
      delivery.withdraw(_table.id);
      await conversation.staySilentUntilSkipped();
      await conversation.giveNext();

      expect(conversation.tellings, [_telling(_table), _telling(_parcel)]);
      expect(conversation.reports, isEmpty);
    });

    test('should let the voice finish a withdrawn result first', () async {
      delivery
        ..add(_table)
        ..add(_parcel);
      await conversation.giveNext();
      delivery.withdraw(_table.id);
      await conversation.giveNext();
      await conversation.voiceSays(_tableTold);
      await conversation.giveNext();
      await conversation.voiceSays(_parcelTold);

      expect(conversation.tellings, [_telling(_table), _telling(_parcel)]);
      expect(conversation.reports, [_told(_parcel)]);
    });

    test('should not report what the user read before it was told', () async {
      delivery.add(_backup);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();
      delivery.withdraw(_backup.id);

      await conversation.voiceSays(_backupTold);

      expect(conversation.reports, [_unread(_backup)]);
    });

    test('should have nothing next when the only result was read', () async {
      delivery
        ..add(_table)
        ..withdraw(_table.id);
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, isEmpty);
      expect(
        conversation.call.state,
        const LiveOngoing(phase: LivePhase.listening),
      );
    });
  });

  group('Bubble', () {
    test('should go from working to the result without a pause', () async {
      final looks = <BubbleLook>[];
      conversation.call.states.listen((state) => looks.add(state.bubble));
      await conversation.emit([
        const RequestHandedOver(id: '1', text: 'Find a table'),
      ]);

      delivery.add(_table);
      conversation.call.requestFinished('1');
      await conversation.giveNext();
      await conversation.voiceSays(_tableTold);

      expect(looks, const [
        (
          look: LiveLook.listening,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: true,
        ),
        (
          look: LiveLook.resultNext,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: false,
        ),
        (
          look: LiveLook.resultNext,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: false,
        ),
        (
          look: LiveLook.listening,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: false,
        ),
        (
          look: LiveLook.talking,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: false,
        ),
        (
          look: LiveLook.listening,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: false,
        ),
      ]);
    });

    test('should keep the droplet for the next result', () async {
      delivery
        ..add(_table)
        ..add(_parcel);
      await conversation.giveNext();
      await conversation.voiceBegins('Canto da Vila has');

      expect(conversation.call.state.bubble, (
        look: LiveLook.talking,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: true,
      ));
    });
  });

  group('Long results', () {
    test('should sum up a result that takes too long to read out', () async {
      final trip = News(
        id: 'trip',
        kind: NewsKind.result,
        text: 'The train leaves Lisbon at nine and arrives at noon. ' * 8,
      );
      delivery.add(trip);
      await conversation.giveNext();
      await conversation.voiceSays('Your train leaves Lisbon in the morning.');

      expect(conversation.tellings, [
        Telling(kind: trip.kind, text: trip.text, isSummary: true),
      ]);
      expect(conversation.reports, [_told(trip)]);
    });

    test('should recognize a short summary of a very long result', () async {
      String word(int number) => 'word${String.fromCharCode(0x4E00 + number)}';
      final report = News(
        id: 'report',
        kind: NewsKind.result,
        text: [for (var i = 0; i < 400; i++) word(i)].join(' '),
      );
      delivery.add(report);
      await conversation.giveNext();

      await conversation.voiceSays(
        'In short, ${word(7)}, ${word(90)}, '
        '${word(150)} and ${word(320)}.',
      );

      expect(conversation.reports, [_told(report)]);
    });

    test('should give the rest only once the user heard it', () async {
      delivery.add(_table);
      await conversation.giveNext();
      final turnId = await conversation.voiceBegins(_tableTold);
      final restsWhileTelling = conversation.voice.notedRests.length;

      await conversation.emit([
        VoiceSaid(turnId: turnId, text: _tableTold, turn: VoiceTurn.finished),
      ]);

      expect(restsWhileTelling, 0);
      expect(conversation.voice.notedRests, [_telling(_table)]);
    });

    test('should give the rest when a result is told late', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();
      final restsWhileUnread = conversation.voice.notedRests.length;

      await conversation.voiceSays(_tableTold);

      expect(restsWhileUnread, 0);
      expect(conversation.voice.notedRests, [
        _telling(_table, reason: TellingReason.wasSkipped),
      ]);
    });
  });

  group('End of the call', () {
    test('should leave everything unread before anything was told', () async {
      delivery
        ..add(_table)
        ..add(_parcel);

      await conversation.call.hangUp();
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, isEmpty);
      expect(conversation.reports, [_unread(_table), _unread(_parcel)]);
      expect(conversation.isClosed, isTrue);
    });

    test('should leave a result unread that never came to a start', () async {
      final starting = _Conversation();
      starting.call.start();
      starting.delivery.add(_table);

      await starting.emit([const CallEnded(NotSignedIn())]);

      expect(starting.reports, [_unread(_table)]);
      expect(starting.isClosed, isTrue);
    });

    test('should leave a result unread that the voice had not begun', () async {
      delivery
        ..add(_table)
        ..add(_parcel);
      await conversation.giveNext();

      await conversation.emit([const CallEnded(ConnectionLost())]);
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [_telling(_table)]);
      expect(conversation.reports, [_unread(_table), _unread(_parcel)]);
    });

    test('should leave a result unread in the middle of telling it', () async {
      delivery.add(_table);
      await conversation.giveNext();
      await conversation.voiceBegins('Canto da Vila has');

      await conversation.emit([const CallEnded(TimeLimitReached())]);

      expect(conversation.reports, [_unread(_table)]);
    });

    test('should leave a result unread that waits to be finished', () async {
      delivery.add(_terrace);
      await conversation.giveNext();
      await conversation.voiceIsCutOff(
        'Canto da Vila has a',
        byUser: 'I have to go.',
      );

      await conversation.call.hangUp();
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, [_telling(_terrace)]);
      expect(conversation.reports, [_unread(_terrace)]);
    });

    test('should not report again what was already settled', () async {
      delivery
        ..add(_backup)
        ..add(_table);
      await conversation.giveNext();
      await conversation.staySilentUntilSkipped();
      await conversation.staySilentUntilSkipped();
      await conversation.voiceSays(_tableTold);

      await conversation.call.hangUp();
      await pumpEventQueue();

      expect(conversation.reports, [_unread(_backup), _told(_table)]);
    });

    test('should leave out what the user has read meanwhile', () async {
      delivery
        ..add(_table)
        ..add(_parcel);
      await conversation.giveNext();
      delivery.withdraw(_table.id);

      await conversation.call.hangUp();
      await pumpEventQueue();

      expect(conversation.reports, [_unread(_parcel)]);
    });

    test('should do nothing with what arrives after the end', () async {
      await conversation.call.hangUp();
      await pumpEventQueue();

      delivery
        ..add(_table)
        ..note('Now asking Canto da Vila.');
      await conversation.staySilentUntilSkipped();

      expect(conversation.tellings, isEmpty);
      expect(conversation.voice.notes, isEmpty);
      expect(conversation.reports, isEmpty);
    });
  });
}
