import 'package:apollo/assistant/data/shared_preferences_chat_shelf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesChatShelf', () {
    late SharedPreferencesChatShelf repository;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      repository = SharedPreferencesChatShelf(SharedPreferencesAsync());
    });

    test('should tell a row that was emptied from one never used', () async {
      expect(await repository.load(), isNull);

      await repository.save([]);
      expect(await repository.load(), isEmpty);

      await repository.clear();
      expect(await repository.load(), isNull);
    });

    test('should restore chats in their order', () async {
      await repository.save(['trip', 'lunch']);

      expect(await repository.load(), ['trip', 'lunch']);
    });
  });
}
