import 'package:apollo/chat/domain/message_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WordQuery', () {
    for (final (query, text) in [
      ('runn', 'Go running on Sunday'),
      ('SUNDAY run', 'Go running on Sunday'),
      ("don't", "I don't know"),
      ('foo_bar', 'Call foo_bar() twice'),
      ('C++', 'Port it to C++ first'),
      ('"quoted"', 'A quoted word'),
      ('.*', '.* x'),
      ('हिन्दी', 'यह हिन्दी है'),
      ('番茄', '番茄炒蛋'),
    ]) {
      final finds = query != '.*';
      test('should ${finds ? 'find' : 'not find'} "$text" for "$query"', () {
        expect(WordQuery(query).matches(text), finds);
      });
    }

    for (final query in ['', '  ', '--', '🎉', 'unning', 'sunday flight']) {
      test('should not find a sentence for "$query"', () {
        expect(WordQuery(query).matches('Go running on Sunday 🎉 --'), isFalse);
      });
    }

    test('should highlight whole words and join neighbours', () {
      expect(
        WordQuery('notic peri').highlight('Your notice period, then notices'),
        const [
          SnippetPart('Your '),
          SnippetPart('notice period', isMatch: true),
          SnippetPart(', then '),
          SnippetPart('notices', isMatch: true),
        ],
      );
    });

    test('should leave text plain when nothing can match', () {
      expect(WordQuery('--').highlight('a -- b'), const [
        SnippetPart('a -- b'),
      ]);
    });

    test('should cut an excerpt around the first match', () {
      final text = '${'before ' * 40}needle ${'after ' * 80}';

      final excerpt = WordQuery('needle').excerpt(text);

      expect(excerpt, [
        const SnippetPart('…before before before before before '),
        const SnippetPart('needle', isMatch: true),
        SnippetPart(' ${'after ' * 33}…'),
      ]);
    });

    test('should not split emoji when words are too long to cut between', () {
      final excerpt = WordQuery('needle')
          .excerpt('${'🍅' * 200}needle${'🍅' * 200}');

      expect(excerpt, [
        SnippetPart('…${'🍅' * 30}'),
        const SnippetPart('needle', isMatch: true),
        SnippetPart('${'🍅' * 87}…'),
      ]);
    });
  });
}
