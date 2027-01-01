/// `voice` is null until the user chooses one, which leaves it to Hermes. A
/// call that is quiet for `quietTime` hangs up, or never when that is null.
typedef LivePreferences = ({
  bool opensInLive,
  String? voice,
  Duration? quietTime,
});

const LivePreferences defaultLivePreferences = (
  opensInLive: false,
  voice: null,
  quietTime: Duration(minutes: 2),
);

abstract interface class LivePreferencesRepository() {
  Future<LivePreferences> load();

  Future<void> save(LivePreferences preferences);
}

/// Loaded once, because opening the assistant must not wait for them.
final class LiveSettings._(
  final LivePreferencesRepository _repository,
  var LivePreferences _preferences,
) {
  static Future<LiveSettings> load(
    LivePreferencesRepository repository,
  ) async => LiveSettings._(repository, await repository.load());

  LivePreferences get preferences => _preferences;

  Future<void> save(LivePreferences preferences) async {
    await _repository.save(preferences);
    _preferences = preferences;
  }
}
