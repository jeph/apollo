import 'package:apollo/assistant/data/shared_preferences_auto_dismiss.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesAutoDismiss', () {
    test('should be off until a time is saved, and again after turning it '
        'off', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final repository = SharedPreferencesAutoDismiss(SharedPreferencesAsync());
      expect(await repository.load(), isNull);

      await repository.save(const Duration(days: 7));
      expect(await repository.load(), const Duration(days: 7));

      await repository.save(null);
      expect(await repository.load(), isNull);
    });
  });
}
