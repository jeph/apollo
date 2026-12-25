import 'package:apollo/assistant/data/shared_preferences_assistant_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesAssistantPreferences', () {
    late SharedPreferencesAssistantPreferences repository;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      repository = SharedPreferencesAssistantPreferences(
        SharedPreferencesAsync(),
      );
    });

    test('should let Hermes see the screen until it is turned off', () async {
      expect(await repository.maySeeScreen(), isTrue);

      await repository.setMaySeeScreen(allowed: false);
      expect(await repository.maySeeScreen(), isFalse);
    });
  });
}
