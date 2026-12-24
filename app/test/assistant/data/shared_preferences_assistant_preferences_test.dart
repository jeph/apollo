import 'package:apollo/assistant/data/shared_preferences_assistant_preferences.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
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

    test('should neither send nor read aloud on its own by default', () async {
      expect(await repository.load(), (
        screenAccess: true,
        sendWhenQuiet: false,
        readAloud: false,
        voice: null,
      ));
    });

    for (final preferences in [
      (screenAccess: false, sendWhenQuiet: false, readAloud: true, voice: null),
      (
        screenAccess: true,
        sendWhenQuiet: true,
        readAloud: false,
        voice: 'en-gb-x-rjs-local',
      ),
    ]) {
      test('should reload $preferences after saving it', () async {
        await repository.save(preferences);

        expect(await repository.load(), preferences);
      });
    }

    test('should forget the voice when it is automatic again', () async {
      await repository.save((
        screenAccess: true,
        sendWhenQuiet: false,
        readAloud: true,
        voice: 'en-gb-x-rjs-local',
      ));
      await repository.save(defaultAssistantPreferences);

      expect(await repository.load(), defaultAssistantPreferences);
    });
  });
}
