import 'dart:convert';

import 'package:apollo/live/data/chat_gpt_wording.dart';
import 'package:apollo/live/data/voice_texts.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Sent = ({String channel, String text});

void main() {
  late List<_Sent> sent;
  late VoiceTexts texts;

  setUp(() {
    sent = [];
    texts = VoiceTexts((message) {
      if (jsonDecode(message) case {
        'type': 'session.context.append',
        'channel': final String channel,
        'content': [{'type': 'input_text', 'text': final String text}],
      }) {
        sent.add((channel: channel, text: text));
      }
    });
  });

  final numbers = [for (var i = 0; i < 300; i++) '${i * 7919}.'].join(' ');
  final table = Telling(kind: NewsKind.result, text: numbers, isSummary: true);

  int bytesOf(_Sent message) => utf8.encode(message.text).length;

  group('Giving texts to the voice', () {
    test('should say one text aloud and give the rest quietly', () {
      texts
        ..tell(table)
        ..noteRest(table);

      expect(sent.first.channel, 'speakable');
      expect(
        {for (final message in sent.skip(1)) message.channel},
        {'commentary'},
      );
      expect(sent.map(bytesOf), everyElement(lessThanOrEqualTo(1000)));
    });

    test('should pass on progress quietly', () {
      texts.note('Checking restaurants.');

      final (:channel, :text) = sent.single;
      expect(channel, 'commentary');
      expect(text, endsWith('Checking restaurants.'));
    });

    test('should pass on every screen quietly in one text', () {
      final reports = [
        const ScreenShared(),
        const ScreenNotShared(),
        const ScreenMovedOn(),
        ScreenDescribed('ä' * 450),
        for (final obstacle in ScreenObstacle.values)
          ScreenOutOfSight(obstacle),
        const ScreenNoLongerShared(),
      ]..forEach(texts.noteScreen);

      expect(sent, hasLength(reports.length));
      expect({for (final message in sent) message.channel}, {'commentary'});
      expect(sent.map(bytesOf), everyElement(lessThanOrEqualTo(1000)));
    });

    test('should give nothing when there is nothing to know', () {
      texts
        ..note(' \n ')
        ..noteRest(const Telling(kind: NewsKind.result, text: 'All done.'));

      expect(sent, isEmpty);
    });
  });

  group('A text with too many tokens', () {
    test('should be told again in a form that always fits', () {
      texts
        ..tell(table)
        ..onTooManyTokens();

      expect(sent, hasLength(2));
      expect(sent.last.channel, 'speakable');
      expect(bytesOf(sent.last), lessThanOrEqualTo(500));
    });

    test('should fit at once when it is told a second time', () {
      texts
        ..tell(table)
        ..onTooManyTokens()
        ..tell(table);

      expect(bytesOf(sent.last), lessThanOrEqualTo(500));
    });

    test('should leave everything for the rest that was not told', () {
      texts
        ..tell(table)
        ..onTooManyTokens();
      final told = sent.last.text;

      texts.noteRest(table);

      final rest = [for (final message in sent.skip(2)) message.text].join(' ');
      expect([
        for (final number in numbers.split(' '))
          if (!told.contains(number) && !rest.contains(number)) number,
      ], isEmpty);
    });

    test('should be known quietly in several parts', () {
      texts
        ..note(numbers.substring(0, 900))
        ..onTooManyTokens();

      final parts = sent.skip(1).toList();
      expect(parts, hasLength(greaterThan(1)));
      expect(parts.map(bytesOf), everyElement(lessThanOrEqualTo(500)));
    });

    test('should be split when it is about the screen', () {
      texts
        ..noteScreen(ScreenDescribed(numbers.substring(0, 900)))
        ..onTooManyTokens();

      final [_, first, ...rest] = sent;
      expect(first.text, startsWith(screenLead));
      expect(rest, isNotEmpty);
      expect(
        rest.map((message) => message.text),
        everyElement(startsWith(restOfScreenLead)),
      );
      expect(sent.skip(1).map(bytesOf), everyElement(lessThanOrEqualTo(500)));
    });

    test('should be left out when the screen has changed since', () {
      texts
        ..noteScreen(ScreenDescribed(numbers.substring(0, 900)))
        ..noteScreen(const ScreenMovedOn())
        ..onTooManyTokens();

      expect(sent, hasLength(2));
    });

    test('should be found among others that are waiting', () {
      texts
        ..note('Still looking.')
        ..tell(table)
        ..note('Almost there.')
        ..onTooManyTokens();

      expect(sent.last.channel, 'speakable');
    });

    test('should be the oldest one that can have too many', () {
      texts
        ..note('Still looking.')
        ..note('First. ${'7, ' * 200}')
        ..note('Second. ${'word ' * 180}')
        ..onTooManyTokens();

      expect(sent[3].text, contains('First.'));
    });

    test('should not be mistaken for one that OpenAI took', () {
      texts
        ..tell(table)
        ..onAccepted()
        ..note('Still looking.')
        ..onTooManyTokens();

      expect(sent, hasLength(2));
    });
  });
}
