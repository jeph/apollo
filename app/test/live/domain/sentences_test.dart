import 'package:apollo/live/domain/sentences.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _split(String text) => splitBetweenSentences(text, maxBytes: 500);

void main() {
  group('Splitting a long text', () {
    test('should keep a text that fits', () {
      final text = 'a' * 500;

      expect(_split(text), [text]);
    });

    test('should have no parts without text', () {
      expect(_split(' \n '), isEmpty);
    });

    test('should split after the last sentence that fits', () {
      final first = 'The train leaves at 9.39. ${'a' * 200} “Really?”';
      final second = '${'b' * 300}.';

      expect(_split('$first $second'), [first, second]);
    });

    test('should keep a sentence that ends exactly at the limit', () {
      final first = '${'a' * 499}.';

      expect(_split('$first Then more.'), [first, 'Then more.']);
    });

    test('should not take a number for the end of a sentence', () {
      final start = '${'a' * 490} costs';

      expect(_split('$start 8.50 euros'), [start, '8.50 euros']);
    });

    test('should split between words when a sentence is too long', () {
      final first = 'a' * 300;
      final second = 'b' * 300;

      expect(_split('$first $second'), [first, second]);
    });

    test('should split between lines of a list', () {
      final first = '- ${'a' * 300}';
      final second = '- ${'b' * 100} and ${'b' * 150}';

      expect(_split('$first\n$second'), [first, second]);
    });

    test('should split between sentences written without spaces', () {
      final first = '${'道' * 100}。';
      final second = '${'山' * 100}。';

      expect(_split('$first$second'), [first, second]);
    });

    test('should move a whole emoji to the next message', () {
      final text = '${'a' * 490}👩‍👩‍👧';

      expect(_split(text), ['a' * 490, '👩‍👩‍👧']);
    });

    test('should keep a combining accent with its letter', () {
      final text = '${'a' * 498}e\u0301';

      expect(_split(text), ['a' * 498, 'e\u0301']);
    });

    test('should split a single character only when it cannot fit', () {
      final text = 'e${'\u0301' * 300}';

      expect(_split(text), ['e${'\u0301' * 249}', '\u0301' * 51]);
    });
  });
}
