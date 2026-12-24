import 'package:apollo/live/data/shared_preferences_live_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesLivePreferences', () {
    late SharedPreferencesLivePreferences repository;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      repository = SharedPreferencesLivePreferences(SharedPreferencesAsync());
    });

    test('should open in text and hang up when quiet by default', () async {
      expect(await repository.load(), (
        opensInLive: false,
        voice: null,
        hangsUpWhenQuiet: true,
      ));
    });

    for (final preferences in [
      (opensInLive: true, voice: 'sol', hangsUpWhenQuiet: true),
      (opensInLive: false, voice: 'maple', hangsUpWhenQuiet: false),
    ]) {
      test('should reload $preferences after saving it', () async {
        await repository.save(preferences);

        expect(await repository.load(), preferences);
      });
    }
  });
}
