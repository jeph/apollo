import 'package:apollo/chat/domain/chat_models.dart';
import 'package:flutter_test/flutter_test.dart';

IncomingChatMessage _incoming({required int? serverMessageId}) =>
    IncomingChatMessage(
      conversationId: 'conv-1',
      serverMessageId: serverMessageId,
      role: ChatMessageRole.assistant,
      content: 'Table booked',
      createdAt: DateTime.utc(2026, 12, 10),
    );

ChatMessage _saved({required int localId, required int? serverMessageId}) =>
    ChatMessage(
      localId: localId,
      conversationId: 'conv-1',
      serverMessageId: serverMessageId,
      role: ChatMessageRole.assistant,
      content: 'Table booked',
      createdAt: DateTime.utc(2026, 12, 10),
    );

void main() {
  group('ChatMessage identity', () {
    test(
      'should stay the same once a message fetched from Hermes is saved',
      () {
        final unsaved = _incoming(serverMessageId: 42).toMessage();
        final saved = _saved(localId: 7, serverMessageId: 42);

        expect(unsaved.localId, isNull);
        expect(unsaved.identity, saved.identity);
        expect(
          PersistedMessageEntry(unsaved).stableKey,
          PersistedMessageEntry(saved).stableKey,
        );
      },
    );

    test('should not confuse a local ID with an equal server ID', () {
      final recordedLocally = _saved(localId: 42, serverMessageId: null);
      final fromHermes = _incoming(serverMessageId: 42).toMessage();

      expect(recordedLocally.identity, isNot(fromHermes.identity));
      expect(recordedLocally.isSameMessageAs(fromHermes), isFalse);
    });

    test('should reject a message with neither a local nor a server ID', () {
      expect(_incoming(serverMessageId: null).toMessage, throwsArgumentError);
    });
  });
}
