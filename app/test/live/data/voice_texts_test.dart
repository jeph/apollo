import 'dart:convert';

import 'package:apollo/live/data/voice_texts.dart';
import 'package:apollo/live/domain/news.dart';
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

  List<_Sent> sentOn(String channel) => [
    for (final message in sent)
      if (message.channel == channel) message,
  ];

  group('Giving texts to the voice', () {
    test('should give the middle quietly before it says one text aloud', () {
      texts.tell(table);

      expect(sentOn('speakable'), [sent.last]);
      expect(bytesOf(sent.last), lessThanOrEqualTo(1000));
      expect(sentOn('commentary'), isNotEmpty);
      expect(
        sentOn('commentary').map(bytesOf),
        everyElement(lessThanOrEqualTo(500)),
      );
    });

    test('should give the middle only once', () {
      texts.tell(table);
      final middle = sentOn('commentary');

      texts
        ..tell(table)
        ..tell(
          Telling(
            kind: table.kind,
            text: table.text,
            reason: TellingReason.wasSkipped,
            isSummary: true,
          ),
        );

      expect(sentOn('commentary'), middle);
      expect(sentOn('speakable'), hasLength(3));
    });

    test('should pass on progress quietly', () {
      texts.note('Checking restaurants.');

      final (:channel, :text) = sent.single;
      expect(channel, 'commentary');
      expect(text, endsWith('Checking restaurants.'));
    });

    test('should give nothing when there is nothing to know', () {
      texts
        ..note(' \n ')
        ..tell(const Telling(kind: NewsKind.result, text: 'All done.'));

      expect(sentOn('commentary'), isEmpty);
    });
  });

  group('A text with too many tokens', () {
    test('should be told again in a form that always fits', () {
      texts
        ..tell(table)
        ..onTooManyTokens();

      expect(sentOn('speakable'), hasLength(2));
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

    test('should get all of it once before it is told again', () {
      final result = [for (var i = 100; i < 400; i++) 'n$i.'].join(' ');
      texts
        ..tell(
          Telling(
            kind: NewsKind.result,
            text: result,
            request: 'x' * 200,
            isSummary: true,
          ),
        )
        ..onTooManyTokens();

      final known = [
        ...sentOn('commentary'),
        sent.last,
      ].map((message) => message.text).join(' ');
      expect([
        for (final word in result.split(' ')) word.allMatches(known).length,
      ], everyElement(1));
    });

    test('should keep long words whole when it is told again', () {
      final hash = 'c0ffee' * 7;
      texts
        ..tell(
          Telling(
            kind: NewsKind.result,
            text: '$hash. ${'Fixed. ' * 200}',
            request: 'x' * 200,
            isSummary: true,
          ),
        )
        ..onTooManyTokens();

      expect(sent.last.text, contains(hash));
    });

    test('should be known quietly in several parts', () {
      texts
        ..note(numbers.substring(0, 900))
        ..onTooManyTokens();

      final parts = sent.skip(1).toList();
      expect(parts, hasLength(greaterThan(1)));
      expect(parts.map(bytesOf), everyElement(lessThanOrEqualTo(500)));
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
      texts.tell(table);
      final given = sent.length;
      for (var i = 0; i < given; i++) {
        texts.onAccepted();
      }
      texts
        ..note('Still looking.')
        ..onTooManyTokens();

      expect(sent, hasLength(given + 1));
    });
  });
}
