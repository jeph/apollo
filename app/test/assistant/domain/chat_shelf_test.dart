import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/assistant_fakes.dart';

void main() {
  group('ChatShelf', () {
    late MemoryChatShelfRepository repository;
    late ChatShelf shelf;

    setUp(() async {
      repository = MemoryChatShelfRepository();
      shelf = await ChatShelf.load(repository);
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

      final restarted = await ChatShelf.load(repository);

      expect(restarted.ids, ['trip', 'plants']);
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

      final restarted = await ChatShelf.load(repository);

      expect(restarted.ids, isEmpty);
      expect(restarted.wasUsed, isTrue);
    });

    test('should know after a restart that the user emptied it', () async {
      expect(shelf.wasUsed, isFalse);
      shelf
        ..add('trip')
        ..remove('trip');

      final restarted = await ChatShelf.load(repository);

      expect(restarted.ids, isEmpty);
      expect(restarted.wasUsed, isTrue);
    });
  });
}
