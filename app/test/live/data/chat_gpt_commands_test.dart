import 'dart:convert';

import 'package:apollo/live/data/chat_gpt_commands.dart';
import 'package:flutter_test/flutter_test.dart';

List<Object?> _decode(List<String> messages) => [
  for (final message in messages) jsonDecode(message),
];

List<String> _texts(List<String> messages) => [
  for (final message in messages)
    if (jsonDecode(message) case {
      'content': [{'type': 'input_text', 'text': final String text}],
    })
      text,
];

void main() {
  group('Commands', () {
    test('should ask the voice to tell the result of a request', () {
      final messages = sayMessages(
        'Canto da Vila has a table for two at 8:15.',
        requestId: 'table',
      );

      expect(_decode(messages), [
        {
          'type': 'delegation.context.append',
          'delegation_item_id': 'table',
          'channel': 'speakable',
          'content': [
            {
              'type': 'input_text',
              'text': 'Canto da Vila has a table for two at 8:15.',
            },
          ],
        },
      ]);
    });

    test('should ask the voice to tell news nobody asked for', () {
      final messages = sayMessages('Your parcel has arrived.');

      expect(_decode(messages), [
        {
          'type': 'session.context.append',
          'channel': 'speakable',
          'content': [
            {'type': 'input_text', 'text': 'Your parcel has arrived.'},
          ],
        },
      ]);
    });

    test('should let the voice know about progress quietly', () {
      final messages = noteMessages(
        'Checking restaurants.',
        requestId: 'table',
      );

      expect(_decode(messages), [
        {
          'type': 'delegation.context.append',
          'delegation_item_id': 'table',
          'channel': 'commentary',
          'content': [
            {'type': 'input_text', 'text': 'Checking restaurants.'},
          ],
        },
      ]);
    });

    test('should let the voice know quietly without a request', () {
      final messages = noteMessages('The user is walking.');

      expect(_decode(messages), [
        {
          'type': 'session.context.append',
          'channel': 'commentary',
          'content': [
            {'type': 'input_text', 'text': 'The user is walking.'},
          ],
        },
      ]);
    });

    test('should send nothing when there is nothing to say', () {
      expect(sayMessages(''), isEmpty);
      expect(noteMessages(' \n ', requestId: 'table'), isEmpty);
    });

    test('should close the session', () {
      expect(jsonDecode(closeMessage), {'type': 'session.close'});
    });
  });

  group('Long texts', () {
    test('should fit 500 bytes into one message', () {
      final text = 'a' * 500;

      expect(_texts(sayMessages(text)), [text]);
    });

    test('should send every part for the same request', () {
      final messages = sayMessages('a' * 501, requestId: 'table');

      expect(_decode(messages), [
        {
          'type': 'delegation.context.append',
          'delegation_item_id': 'table',
          'channel': 'speakable',
          'content': [
            {'type': 'input_text', 'text': 'a' * 500},
          ],
        },
        {
          'type': 'delegation.context.append',
          'delegation_item_id': 'table',
          'channel': 'speakable',
          'content': [
            {'type': 'input_text', 'text': 'a'},
          ],
        },
      ]);
    });

    test('should split after the last sentence that fits', () {
      final first = 'The train leaves at 9.39. ${'a' * 200} “Really?”';
      final second = '${'b' * 300}.';

      expect(_texts(sayMessages('$first $second')), [first, second]);
    });

    test('should keep a sentence that ends exactly at the limit', () {
      final first = '${'a' * 499}.';

      expect(_texts(sayMessages('$first Then more.')), [first, 'Then more.']);
    });

    test('should not take a number for the end of a sentence', () {
      final start = '${'a' * 490} costs';

      expect(_texts(sayMessages('$start 8.50 euros')), [start, '8.50 euros']);
    });

    test('should split between words when a sentence is too long', () {
      final first = 'a' * 300;
      final second = 'b' * 300;

      expect(_texts(sayMessages('$first $second')), [first, second]);
    });

    test('should split between lines of a list', () {
      final first = '- ${'a' * 300}';
      final second = '- ${'b' * 100} and ${'b' * 150}';

      expect(_texts(sayMessages('$first\n$second')), [first, second]);
    });

    test('should split between sentences written without spaces', () {
      final first = '${'道' * 100}。';
      final second = '${'山' * 100}。';

      expect(_texts(sayMessages('$first$second')), [first, second]);
    });

    test('should move a whole emoji to the next message', () {
      final text = '${'a' * 490}👩‍👩‍👧';

      expect(_texts(sayMessages(text)), ['a' * 490, '👩‍👩‍👧']);
    });

    test('should keep a combining accent with its letter', () {
      final text = '${'a' * 498}e\u0301';

      expect(_texts(sayMessages(text)), ['a' * 498, 'e\u0301']);
    });

    test('should split a single character only when it cannot fit', () {
      final text = 'e${'\u0301' * 300}';

      expect(_texts(sayMessages(text)), ['e${'\u0301' * 249}', '\u0301' * 51]);
    });
  });
}
