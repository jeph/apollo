import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_setup.dart';

final class MemoryLivePreferencesRepository
    implements LivePreferencesRepository {
  new([this.stored = defaultLivePreferences]);

  LivePreferences stored;
  bool saves = true;

  @override
  Future<LivePreferences> load() async => stored;

  @override
  Future<void> save(LivePreferences preferences) async {
    if (!saves) throw const FormatException();
    stored = preferences;
  }
}

final class FakeLiveSetup implements LiveSetupSource {
  LiveSetup setup = (
    isSignedIn: true,
    voices: ['juniper', 'maple', 'sol'],
    defaultVoice: 'juniper',
  );
  LiveSetupFailure? failure;

  @override
  Future<LiveSetup> load() async {
    if (failure case final failure?) throw failure;
    return setup;
  }
}
