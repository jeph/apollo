import 'package:apollo/assistant/data/shared_preferences_assistant_view.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesAssistantView', () {
    late SharedPreferencesAssistantView repository;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      repository = SharedPreferencesAssistantView(SharedPreferencesAsync());
    });

    test('should have nothing before the first opening', () async {
      expect(await repository.load(), isNull);
    });

    for (final (view, stored) in <(AssistantView, String)>[
      (newChatView, 'new'),
      ((place: AssistantPlace.chat, conversationId: 'new'), 'chat:new'),
      ((place: AssistantPlace.allChats, conversationId: null), 'chats'),
      ((place: AssistantPlace.inbox, conversationId: null), 'inbox'),
    ]) {
      test('should restore $stored, as Android knows it', () async {
        await repository.save(view);

        expect(await repository.load(), view);
        expect(await SharedPreferencesAsync().getAll(), {'view': stored});
      });
    }
  });
}
