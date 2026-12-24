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

    test('should leave phone control off until it is turned on', () async {
      expect(await repository.isEnabled(), isFalse);
    });

    test('should remember that phone control was turned off again', () async {
      await repository.setEnabled(enabled: true);
      await repository.setEnabled(enabled: false);

      expect(await repository.isEnabled(), isFalse);
    });

    test('should report a change once it can be loaded', () async {
      final loaded = repository.changes.first.then(
        (_) => repository.isEnabled(),
      );

      await repository.setEnabled(enabled: true);

      expect(await loaded, isTrue);
    });
  });
}
