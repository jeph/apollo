import 'dart:async';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

void main() {
  group('Loading the chat lists', () {
    late TestChatStack stack;

    setUp(() => stack = TestChatStack.create());
    tearDown(() => stack.dispose());

    test(
      'should have the stored chats and cards once they are loaded',
      () async {
        final now = DateTime.utc(2026);
        await stack.conversations.upsert(
          Conversation(id: 'trip', createdAt: now, updatedAt: now),
        );
        await stack.localStore.upsertInboxCards([
          InboxCard(
            cardId: 7,
            title: null,
            content: 'Report',
            createdAt: now,
            isRead: false,
            conversationId: null,
          ),
        ]);
        final controller = ChatController(service: stack.service);
        addTearDown(controller.dispose);

        await controller.loadLists();

        expect(controller.conversations.map((chat) => chat.id), ['trip']);
        expect(controller.inboxCards.map((card) => card.cardId), [7]);
      },
    );

    test('should finish loading when nothing is stored', () async {
      await stack.controller.loadLists();

      expect(stack.controller.conversations, isEmpty);
      expect(stack.controller.inboxCards, isEmpty);
    });

    test('should not hold up the app when the database is damaged', () async {
      final failures = <Object>[];

      await runZonedGuarded(() async {
        final damaged = TestChatStack.create();
        await damaged.db.customStatement('DROP TABLE conversations');
        await damaged.controller.loadLists();
        await damaged.dispose();
      }, (error, _) => failures.add(error));

      expect(failures, isNotEmpty);
    });
  });
}
