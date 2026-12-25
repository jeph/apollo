/// A call that is told to hang up when it is quiet does so after this long.
const longestQuiet = Duration(minutes: 2);

/// `voice` is null until the user chooses one, which leaves it to Hermes.
typedef LivePreferences = ({
  bool opensInLive,
  String? voice,
  bool hangsUpWhenQuiet,
});

const LivePreferences defaultLivePreferences = (
  opensInLive: false,
  voice: null,
  hangsUpWhenQuiet: true,
);

abstract interface class LivePreferencesRepository() {
  Future<LivePreferences> load();

  Future<void> save(LivePreferences preferences);
}

/// Loaded once, because the power button must not wait for them.
final class LiveSettings._(
  final LivePreferencesRepository _repository,
  var LivePreferences _preferences,
) {
  static Future<LiveSettings> load(
    LivePreferencesRepository repository,
  ) async => LiveSettings._(repository, await repository.load());

  LivePreferences get preferences => _preferences;

  /// How long a quiet call lasts. Null when it never ends by itself.
  Duration? get quietTime =>
      _preferences.hangsUpWhenQuiet ? longestQuiet : null;

  Future<void> save(LivePreferences preferences) async {
    await _repository.save(preferences);
    _preferences = preferences;
  }
}
