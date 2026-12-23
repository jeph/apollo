import 'dart:async';

import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/message_search_controller.dart';
import 'package:flutter_test/flutter_test.dart';

const MessageSearchResult _device = (
  matches: [],
  reach: MessageSearchReach.deviceOnly,
);
const MessageSearchResult _hermes = (
  matches: [],
  reach: MessageSearchReach.everything,
);
const MessageSearchResult _firstPage = (
  matches: [],
  reach: MessageSearchReach.hasMore,
);

void main() {
  group('MessageSearchController', () {
    late List<String> queries;
    late List<Completer<MessageSearchResult>> replies;
    late MessageSearchController search;

    setUp(() {
      queries = [];
      replies = [];
      Future<MessageSearchResult> reply(String query) {
        queries.add(query);
        replies.add(Completer());
        return replies.last.future;
      }

      search = MessageSearchController(
        search: reply,
        searchOlder: (query, {required shown}) => reply('$query, older'),
      );
    });

    testWidgets('should search once typing pauses', (tester) async {
      addTearDown(search.dispose);
      search.updateQuery('not');
      await tester.pump(const Duration(milliseconds: 100));
      search.updateQuery('notice ');
      expect(search.isSearching, isTrue);
      await tester.pump(messageSearchDelay);

      expect(queries, ['notice']);
      replies.single.complete(_hermes);
      await tester.pump();
      expect((search.isSearching, search.result), (false, _hermes));
    });

    testWidgets('should ignore replies to earlier queries', (tester) async {
      addTearDown(search.dispose);
      search.updateQuery('first');
      await tester.pump(messageSearchDelay);
      search.updateQuery('second');
      await tester.pump(messageSearchDelay);

      replies.last.complete(_hermes);
      await tester.pump();
      replies.first.complete(_device);
      await tester.pump();

      expect(search.result, _hermes);
    });

    testWidgets('should drop results and pending work when cleared', (
      tester,
    ) async {
      addTearDown(search.dispose);
      search.updateQuery('notice');
      await tester.pump(messageSearchDelay);
      search.updateQuery('');
      replies.single.complete(_hermes);
      await tester.pump(messageSearchDelay);

      expect((search.isSearching, search.result), (false, null));
      expect(queries, hasLength(1));
    });

    testWidgets('should load one page at a time while more remain', (
      tester,
    ) async {
      addTearDown(search.dispose);
      search.updateQuery('notice');
      await tester.pump(messageSearchDelay);
      replies.last.complete(_firstPage);
      await tester.pump();

      unawaited(search.loadMore());
      unawaited(search.loadMore());
      expect(queries, ['notice', 'notice, older']);
      replies.last.complete(_hermes);
      await tester.pump();
      unawaited(search.loadMore());

      expect(search.result, _hermes);
      expect(queries, hasLength(2));
    });

    testWidgets('should drop an older page once the query changes', (
      tester,
    ) async {
      addTearDown(search.dispose);
      search.updateQuery('notice');
      await tester.pump(messageSearchDelay);
      replies.last.complete(_firstPage);
      await tester.pump();
      unawaited(search.loadMore());
      final older = replies.last;
      search.updateQuery('rent');
      await tester.pump(messageSearchDelay);
      replies.last.complete(_firstPage);
      await tester.pump();
      older.complete(_hermes);
      await tester.pump();

      expect(search.result, _firstPage);
      unawaited(search.loadMore());
      expect(queries.last, 'rent, older');
    });

    testWidgets('should stay quiet after disposal', (tester) async {
      search.updateQuery('notice');
      await tester.pump(messageSearchDelay);
      search.dispose();
      replies.single.complete(_hermes);
      await tester.pump();
    });
  });
}
