import 'package:apollo/phone_control/data/shared_preferences_phone_control_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesPhoneControlPreferences', () {
    late SharedPreferencesPhoneControlPreferences repository;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      repository = SharedPreferencesPhoneControlPreferences(
        SharedPreferencesAsync(),
      );
    });

    test('should be off and ask before sensitive actions by default', () async {
      expect(await repository.load(), (enabled: false, confirmSensitive: true));
    });

    for (final preferences in [
      (enabled: true, confirmSensitive: true),
      (enabled: false, confirmSensitive: false),
    ]) {
      test('should reload $preferences after saving it', () async {
        await repository.save(preferences);

        expect(await repository.load(), preferences);
      });
    }

    test('should report a change once it can be loaded', () async {
      final loaded = repository.changes.first.then((_) => repository.load());

      await repository.save((enabled: true, confirmSensitive: false));

      expect(await loaded, (enabled: true, confirmSensitive: false));
    });
  });
}
