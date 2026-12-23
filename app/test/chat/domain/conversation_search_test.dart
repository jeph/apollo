import 'package:apollo/chat/domain/conversation_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConversationSearch', () {
    test('should ignore case and surrounding spaces', () {
      expect(
        ConversationSearch('  SOMETHING ').match('Try something new.'),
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
      test('should find "$text" for "$query"', () {
        final search = ConversationSearch(query);

        expect(search.match('Check ($text) today.'), ConversationMatch.similar);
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
        expect(ConversationSearch(query).match(text), ConversationMatch.none);
      });
    }

    test('should preserve partial literal matches including symbols', () {
      expect(
        ConversationSearch('駅.').match('Meet at 新宿駅.'),
        ConversationMatch.exact,
      );
    });
  });
}
