import 'package:apollo/appearance/data/shared_preferences_appearance_repository.dart';
import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesAppearanceRepository', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    test('should load auto when no preference has been persisted', () async {
      final repository = SharedPreferencesAppearanceRepository(
        preferences: SharedPreferencesAsync(),
      );

      expect(await repository.load(), equals(AppearanceMode.auto));
    });

    test('should persist and reload selected appearance mode', () async {
      final repository = SharedPreferencesAppearanceRepository(
        preferences: SharedPreferencesAsync(),
      );

      await repository.save(AppearanceMode.dark);
      expect(await repository.load(), equals(AppearanceMode.dark));

      await repository.save(AppearanceMode.light);
      expect(await repository.load(), equals(AppearanceMode.light));
    });

    for (final (stored, mode) in [
      ('auto', AppearanceMode.auto),
      ('light', AppearanceMode.light),
      ('dark', AppearanceMode.dark),
    ]) {
      test('should keep reading a saved "$stored" preference', () async {
        final prefs = SharedPreferencesAsync();
        await prefs.setString('apollo.appearance_mode', stored);

        expect(
          await SharedPreferencesAppearanceRepository(preferences: prefs)
              .load(),
          equals(mode),
        );
      });
    }

    test(
      'should fall back to auto when stored string is unrecognized',
      () async {
        final prefs = SharedPreferencesAsync();
        await prefs.setString(appearanceModePreferenceKey, 'corrupted-value');
        final repository = SharedPreferencesAppearanceRepository(
          preferences: prefs,
        );

        expect(await repository.load(), equals(AppearanceMode.auto));
      },
    );
  });
}
