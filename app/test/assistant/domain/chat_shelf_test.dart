import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';

void main() {
  group('ChatShelf', () {
    late MemoryChatShelfRepository repository;
    late FixedChatClock clock;
    late ChatShelf shelf;

    setUp(() async {
      repository = MemoryChatShelfRepository();
      clock = FixedChatClock();
      shelf = await ChatShelf.load(repository, now: clock.now);
    });

    test('should start empty', () => expect(shelf.ids, isEmpty));

    test('should keep the order in which chats were opened', () {
      shelf
        ..add('trip')
        ..add('lunch')
        ..add('trip');

      expect(shelf.ids, ['trip', 'lunch']);
    });

    test('should put a chat that is opened again at the end', () {
      shelf
        ..add('trip')
        ..add('lunch')
        ..remove('trip')
        ..add('trip');

      expect(shelf.ids, ['lunch', 'trip']);
    });

    test('should be the same after a restart', () async {
      shelf
        ..add('trip')
        ..add('lunch')
        ..add('plants')
        ..remove('lunch');

      final restarted = await ChatShelf.load(repository, now: clock.now);

      expect(restarted.ids, ['trip', 'plants']);
    });

    group('with chats that may be idle for an hour', () {
      Duration left(ChatShelf shelf, String id, {DateTime? lastMessageAt}) =>
          shelf.timeLeft(
            id,
            limit: const Duration(hours: 1),
            lastMessageAt: lastMessageAt,
          );

      test('should count from the last look, also after a restart', () async {
        shelf.add('trip');
        clock.advance(const Duration(minutes: 20));
        shelf.noteLook('trip');
        clock.advance(const Duration(minutes: 45));

        final restarted = await ChatShelf.load(repository, now: clock.now);

        expect(left(shelf, 'trip'), const Duration(minutes: 15));
        expect(left(restarted, 'trip'), const Duration(minutes: 15));
      });

      test('should count from a message that came after the last look', () {
        shelf.add('trip');
        final looked = clock.now();
        clock.advance(const Duration(minutes: 70));

        expect(left(shelf, 'trip'), const Duration(minutes: -10));
        expect(
          left(
            shelf,
            'trip',
            lastMessageAt: looked.add(const Duration(minutes: 30)),
          ),
          const Duration(minutes: 20),
        );
        expect(
          left(
            shelf,
            'trip',
            lastMessageAt: looked.subtract(const Duration(days: 1)),
          ),
          const Duration(minutes: -10),
        );
      });
    });

    test('should not get a chat back by a look at it', () {
      shelf
        ..add('trip')
        ..remove('trip')
        ..noteLook('trip');

      expect(shelf.ids, isEmpty);
    });

    test('should forget the chats of an old gateway', () async {
      shelf
        ..add('trip')
        ..clear();

      expect(shelf.ids, isEmpty);
      expect(shelf.wasUsed, isFalse);
      expect(repository.stored, isNull);
    });

    test('should stay empty after a restart once it was emptied', () async {
      shelf
        ..add('trip')
        ..add('lunch')
        ..empty();

      final restarted = await ChatShelf.load(repository, now: clock.now);

      expect(restarted.ids, isEmpty);
      expect(restarted.wasUsed, isTrue);
    });

    test('should know after a restart that the user emptied it', () async {
      expect(shelf.wasUsed, isFalse);
      shelf
        ..add('trip')
        ..remove('trip');

      final restarted = await ChatShelf.load(repository, now: clock.now);

      expect(restarted.ids, isEmpty);
      expect(restarted.wasUsed, isTrue);
    });
  });
}
