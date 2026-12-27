import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/storage/data/optional_minutes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _opensInLiveKey = 'apollo.live.opens_in_live';
const _voiceKey = 'apollo.live.voice';
const _quietMinutesKey = 'apollo.live.quiet_minutes';

/// Android reads whether to open in Live as well, in `BubbleMemory`.
final class const SharedPreferencesLivePreferences(
  final SharedPreferencesAsync _preferences,
) implements LivePreferencesRepository {
  @override
  Future<LivePreferences> load() async => (
    opensInLive:
        await _preferences.getBool(_opensInLiveKey) ??
        defaultLivePreferences.opensInLive,
    voice: await _preferences.getString(_voiceKey),
    quietTime: await _preferences.getMinutes(
      _quietMinutesKey,
      usual: defaultLivePreferences.quietTime,
    ),
  );

  @override
  Future<void> save(LivePreferences preferences) async {
    await _preferences.setBool(_opensInLiveKey, preferences.opensInLive);
    await _preferences.setMinutes(_quietMinutesKey, preferences.quietTime);
    if (preferences.voice case final voice?) {
      await _preferences.setString(_voiceKey, voice);
    }
  }
}
