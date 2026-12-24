import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/assistant_fakes.dart';

Conversation _chat(String id, {int? latest = 1}) => Conversation(
  id: id,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  latestMessageId: latest,
);

void main() {
  group('ChatShelf', () {
    late MemoryRemovedChatsRepository removed;
    late ChatShelf shelf;

    setUp(() async {
      removed = MemoryRemovedChatsRepository();
      shelf = await ChatShelf.load(removed);
    });

    List<String> arrange(
      List<Conversation> recent, {
      String? open,
      int capacity = 3,
    }) => [
      for (final chat in shelf.arrange(
        recent,
        openId: open,
        capacity: capacity,
      ))
        chat.id,
    ];
    List<String> ids(String letters, {String? open, int capacity = 3}) =>
        arrange(
          [for (final id in letters.split('')) _chat(id)],
          open: open,
          capacity: capacity,
        );

    test('should start with the most recent chat', () {
      expect(ids('abcd'), ['a', 'b', 'c', 'd']);
    });

    test('should keep the order while replies come in, until the sheet opens '
        'again', () {
      ids('abcd');
      expect(ids('dcab'), ['a', 'b', 'c', 'd']);

      shelf.reset();
      expect(ids('dcab'), ['d', 'c', 'a', 'b']);
    });

    test('should add a new chat at the front', () {
      ids('abc');
      expect(ids('nabc', open: 'n'), ['n', 'a', 'b', 'c']);
    });

    test('should add chats that arrive late behind the more recent ones', () {
      ids('ab');
      expect(ids('axby'), ['a', 'b', 'x', 'y']);
    });

    test('should drop deleted chats', () {
      ids('abc');
      expect(ids('ac'), ['a', 'c']);
    });

    test(
      'should bring an open chat into sight without moving visible ones',
      () {
        ids('abcde');
        expect(ids('abcde', open: 'b'), ['a', 'b', 'c', 'd', 'e']);
        expect(ids('abcde', open: 'e'), ['e', 'a', 'b', 'c', 'd']);
        expect(ids('abcde'), ['e', 'a', 'b', 'c', 'd']);
      },
    );

    test('should keep the open chat in sight when less fits', () {
      ids('abcde', open: 'e', capacity: 5);
      expect(ids('abcde', open: 'e', capacity: 2), ['e', 'a', 'b', 'c', 'd']);
    });

    group('when a chat was removed', () {
      setUp(() {
        ids('abc');
        shelf.remove(_chat('b'));
      });

      test('should leave it out after a restart', () async {
        expect(ids('abc'), ['a', 'c']);

        shelf = await ChatShelf.load(removed);
        expect(ids('abc'), ['a', 'c']);
      });

      test('should bring it back with a new message', () async {
        expect(arrange([_chat('b', latest: 2), _chat('a'), _chat('c')]), [
          'b',
          'a',
          'c',
        ]);

        shelf = await ChatShelf.load(removed);
        expect(ids('abc'), ['a', 'b', 'c']);
      });

      test('should bring it back when the user opens it', () {
        expect(ids('abc', open: 'b'), ['a', 'c', 'b']);
        expect(ids('abc'), ['a', 'c', 'b']);
      });
    });

    test('should let the open chat go', () {
      ids('ab', open: 'a');
      shelf.remove(_chat('a'));

      expect(ids('ab', open: 'a'), ['b']);
      expect(ids('ab'), ['b']);
    });

    test('should forget removed chats that no longer exist', () {
      ids('abc');
      shelf.remove(_chat('a'));
      ids('bc');
      shelf.remove(_chat('b'));

      expect(removed.stored, {'b': 1});
    });

    test('should forget everything about the chats of an old gateway', () {
      ids('ab');
      shelf
        ..remove(_chat('a'))
        ..clear();

      expect(removed.stored, isEmpty);
      expect(ids('ba'), ['b', 'a']);
    });
  });
}
