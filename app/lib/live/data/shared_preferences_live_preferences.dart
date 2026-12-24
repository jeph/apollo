import 'package:apollo/live/domain/live_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _opensInLiveKey = 'apollo.live.opens_in_live';
const _voiceKey = 'apollo.live.voice';
const _hangsUpWhenQuietKey = 'apollo.live.hangs_up_when_quiet';

/// Android reads whether to open in Live as well, in `BubbleMemory`.
final class SharedPreferencesLivePreferences
    implements LivePreferencesRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<LivePreferences> load() async => (
    opensInLive:
        await _preferences.getBool(_opensInLiveKey) ??
        defaultLivePreferences.opensInLive,
    voice: await _preferences.getString(_voiceKey),
    hangsUpWhenQuiet:
        await _preferences.getBool(_hangsUpWhenQuietKey) ??
        defaultLivePreferences.hangsUpWhenQuiet,
  );

  @override
  Future<void> save(LivePreferences preferences) async {
    await _preferences.setBool(_opensInLiveKey, preferences.opensInLive);
    await _preferences.setBool(
      _hangsUpWhenQuietKey,
      preferences.hangsUpWhenQuiet,
    );
    if (preferences.voice case final voice?) {
      await _preferences.setString(_voiceKey, voice);
    }
  }
}
