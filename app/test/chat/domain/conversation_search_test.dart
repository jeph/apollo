import 'package:apollo/chat/domain/conversation_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConversationSearch', () {
    test('should prefer a literal preview over a similar title', () {
      final search = ConversationSearch('  SOMETHING ');

      expect(
        search.match('Soemthing special', 'Try something new.'),
        ConversationMatch.exact,
      );
    });

    for (final (query, text) in [
      ('mispelled', 'misspelled'),
      ('misspelled', 'mispelled'),
      ('soemthing', 'something'),
      ('something', 'soemthing'),
      ('dinnet', 'dinner'),
      ('resrevtion', 'reservation'),
      ('Café menu', 'Café mneu'),
      ('привет', 'првиет'),
      ('travel plans', 'trvael plns'),
    ]) {
      test('should find "$text" inside a preview for "$query"', () {
        final search = ConversationSearch(query);

        expect(
          search.match('Notes', 'Check ($text) today.'),
          ConversationMatch.similar,
        );
      });
    }

    for (final (query, text) in [
      ('cat', 'car'),
      ('2026', '2025'),
      ('zone 3', 'zone 4'),
      ('budget + tax', 'budget - tax'),
      ('denner plans', 'plans for dinner'),
      ('denner plans', 'dinner and plans'),
      ('dinner', 'danger'),
      ('something', 'somewhere'),
    ]) {
      test('should exclude "$text" for "$query"', () {
        expect(
          ConversationSearch(query).match(text, null),
          ConversationMatch.none,
        );
      });
    }

    test('should preserve partial literal matches including symbols', () {
      expect(
        ConversationSearch('駅.').match('Meet at 新宿駅.', null),
        ConversationMatch.exact,
      );
    });
  });
}
