import 'package:apollo/assistant/data/shared_preferences_assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

ChatNews _news(int milliseconds, [int? messageId]) => (
  at: DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true),
  messageId: messageId,
);

void main() {
  group('SharedPreferencesAssistantBubble', () {
    late SharedPreferencesAssistantBubble bubble;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      bubble = SharedPreferencesAssistantBubble();
    });

    Future<Map<String, Object?>> stored() => SharedPreferencesAsync().getAll();

    Future<void> report(
      Map<String, ChatNews> news, {
      String? lastChat = 'lunch',
      bool? needsAnswer,
      bool complete = false,
    }) => bubble.report((
      news: news,
      lastChat: lastChat,
      needsAnswer: needsAnswer,
      complete: complete,
    ));

    test('should stay hidden until the user wants it', () async {
      expect(await bubble.isAlwaysShown(), isFalse);
      await bubble.setAlwaysShown(shown: true);
      expect(await bubble.isAlwaysShown(), isTrue);
    });

    test('should stay while it is pinned and Apollo is paired', () async {
      await bubble.setPinned(pinned: true);
      expect(await bubble.stays(), isFalse);

      await report({});
      expect(await bubble.stays(), isTrue);

      await bubble.setPinned(pinned: false);
      expect(await bubble.stays(), isFalse);
    });

    test('should keep the chosen hat and start without one', () async {
      expect(await bubble.pipHat(), PipHat.none);
      await bubble.setPipHat(PipHat.wizard);
      expect(await bubble.pipHat(), PipHat.wizard);
      expect(await stored(), {'pip.hat': 'wizard'});
    });

    test('should take off a hat that it does not know', () async {
      await SharedPreferencesAsync().setString(
        'pip.hat',
        'from a later version',
      );

      expect(await bubble.pipHat(), PipHat.none);
    });

    test('should keep the chosen hat until told to change it', () async {
      final (:every, :leftOut) = await bubble.pipHatRotation();

      expect(every, isNull);
      expect(leftOut, isEmpty);
    });

    for (final (every, minutes) in [
      (null, -1),
      (Duration.zero, 0),
      (const Duration(days: 7), 10080),
    ]) {
      test('should leave Android $minutes for when Pip changes hats', () async {
        const hats = {PipHat.santa, PipHat.fez};
        await bubble.setPipHatRotation((every: every, leftOut: hats));

        final rotation = await bubble.pipHatRotation();
        expect(rotation.every, every);
        expect(rotation.leftOut, hats);
        expect(await stored(), {
          'pip.hat.every': minutes,
          'pip.hat.leftOut': 'santa,fez',
        });
      });
    }

    test('should ignore hats that it does not know', () async {
      await SharedPreferencesAsync().setString(
        'pip.hat.leftOut',
        'fez,from a later version',
      );

      expect((await bubble.pipHatRotation()).leftOut, {PipHat.fez});
    });

    test('should only put on holiday hats once the user wants them', () async {
      expect(await bubble.overridesHatOnHolidays(), isFalse);
      await bubble.setOverridesHatOnHolidays(overrides: true);
      expect(await bubble.overridesHatOnHolidays(), isTrue);
      expect(await stored(), {'pip.hat.holidays': true});
    });

    for (final (birthday, day) in [
      ((month: 3, day: 7), '--03-07'),
      ((month: 12, day: 25), '--12-25'),
      ((month: 2, day: 29), '--02-29'),
    ]) {
      test('should leave Android the birthday $day', () async {
        await bubble.setBirthday(birthday);

        expect(await bubble.birthday(), birthday);
        expect(await stored(), {'pip.hat.birthday': day});
      });
    }

    test('should have no birthday until it is set and once removed', () async {
      expect(await bubble.birthday(), isNull);
      await bubble.setBirthday((month: 3, day: 7));
      await bubble.setBirthday(null);

      expect(await bubble.birthday(), isNull);
      expect(await stored(), isEmpty);
    });

    test('should let Pip sleep after a while unless told otherwise', () async {
      expect(await bubble.pipBedtime(), defaultPipBedtime);
    });

    for (final (PipBedtime bedtime, minutes) in [
      (
        (awake: const Duration(minutes: 10), sleepy: Duration.zero),
        {'pip.awake': 10, 'pip.sleepy': 0},
      ),
      ((awake: null, sleepy: null), {'pip.awake': -1, 'pip.sleepy': -1}),
    ]) {
      test('should leave Android $minutes for when Pip sleeps', () async {
        await bubble.setPipBedtime(bedtime);

        expect(await bubble.pipBedtime(), bedtime);
        expect(await stored(), minutes);
      });
    }

    test('should leave Android the news and the last chat', () async {
      await report({'lunch': _news(1000, 7), 'travel': _news(2000)});

      expect(await stored(), {
        'paired': true,
        'last': 'lunch',
        'news.lunch': '1000:7',
        'news.travel': '2000:0',
      });
    });

    test('should keep news of a push until Apollo is up to date', () async {
      await bubble.addNews('travel', _news(3000, 9));
      await report({'travel': _news(1000, 4)}, lastChat: null);
      expect(await stored(), {'paired': true, 'news.travel': '3000:9'});

      await report({'lunch': _news(1000, 7)}, complete: true);
      expect(await stored(), {
        'paired': true,
        'last': 'lunch',
        'news.lunch': '1000:7',
      });
    });

    test('should keep a question until it is known to be answered', () async {
      await report({}, needsAnswer: true);
      await bubble.markRead('lunch', 9);
      await report({});
      expect(await stored(), {
        'paired': true,
        'last': 'lunch',
        'question': 'lunch',
      });

      await report({}, needsAnswer: false);
      expect(await stored(), {'paired': true, 'last': 'lunch'});
    });

    test('should drop only what waits for the answer that was given', () async {
      await report({'lunch': _news(1000)}, needsAnswer: true);
      await bubble.addNews('travel', _news(2000));
      await bubble.addNews('garden', _news(3000, 4));

      await bubble.markAnswered('travel');
      await bubble.markAnswered('garden');
      expect(await stored(), {
        'paired': true,
        'last': 'lunch',
        'question': 'lunch',
        'news.lunch': '1000:0',
        'news.garden': '3000:4',
      });

      await bubble.markAnswered('lunch');
      expect(await stored(), {
        'paired': true,
        'last': 'lunch',
        'news.garden': '3000:4',
      });
    });

    test('should drop a chat that was read before Apollo could sync', () async {
      await report({'lunch': _news(1000, 7)});
      await report({});

      expect(await stored(), {'paired': true, 'last': 'lunch'});
    });

    for (final (messageId, throughId, isRead) in [
      (7, 7, true),
      (7, 6, false),
      (null, 1, true),
    ]) {
      test('should ${isRead ? 'drop' : 'keep'} news of message $messageId '
          'read elsewhere up to $throughId', () async {
        await bubble.addNews('lunch', _news(1000, messageId));
        await bubble.markRead('lunch', throughId);
        await bubble.markRead('travel', throughId);

        expect((await stored()).containsKey('news.lunch'), !isRead);
      });
    }

    test(
      'should forget the chats of a gateway, but not the settings',
      () async {
        await bubble.setAlwaysShown(shown: true);
        await bubble.setPipHat(PipHat.fez);
        await bubble.setPipHatRotation((
          every: const Duration(hours: 1),
          leftOut: {PipHat.santa},
        ));
        await bubble.setOverridesHatOnHolidays(overrides: true);
        await bubble.setBirthday((month: 3, day: 7));
        await bubble.setPipBedtime(defaultPipBedtime);
        await report({'lunch': _news(1000, 7)}, needsAnswer: true);
        await SharedPreferencesAsync().setBool('pinned', true);
        await bubble.forgetChats();

        expect(await stored(), {
          'always': true,
          'pip.hat': 'fez',
          'pip.hat.every': 60,
          'pip.hat.leftOut': 'santa',
          'pip.hat.holidays': true,
          'pip.hat.birthday': '--03-07',
          'pip.awake': 3,
          'pip.sleepy': 5,
        });
      },
    );
  });
}
