/// What Hermes knows about Live before a call. `isSignedIn` is null when it
/// can't tell.
typedef LiveSetup = ({
  bool? isSignedIn,
  List<String> voices,
  String defaultVoice,
});

enum LiveSetupFailure implements Exception { offline, failed }

abstract interface class LiveSetupSource() {
  /// Throws a [LiveSetupFailure].
  Future<LiveSetup> load();
}
