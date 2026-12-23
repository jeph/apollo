import 'package:apollo/assistant/data/shared_preferences_removed_chats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesRemovedChats', () {
    late SharedPreferencesRemovedChats repository;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      repository = SharedPreferencesRemovedChats(SharedPreferencesAsync());
    });

    test('should start without removed chats', () async {
      expect(await repository.load(), isEmpty);
    });

    test('should restore removed chats, also ones without messages', () async {
      await repository.save({'trip': 12, 'empty': null});

      expect(await repository.load(), {'trip': 12, 'empty': null});
    });
  });
}
