import 'dart:async';

import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/message_search_controller.dart';
import 'package:flutter_test/flutter_test.dart';

const MessageSearchResult _device = (matches: [], isComplete: false);
const MessageSearchResult _hermes = (matches: [], isComplete: true);

void main() {
  group('MessageSearchController', () {
    late List<String> queries;
    late List<Completer<MessageSearchResult>> replies;
    late MessageSearchController search;

    setUp(() {
      queries = [];
      replies = [];
      search = MessageSearchController((query) {
        queries.add(query);
        replies.add(Completer());
        return replies.last.future;
      });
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

    testWidgets('should stay quiet after disposal', (tester) async {
      search.updateQuery('notice');
      await tester.pump(messageSearchDelay);
      search.dispose();
      replies.single.complete(_hermes);
      await tester.pump();
    });
  });
}
