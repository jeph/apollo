import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

const _alwaysKey = 'always';
const _styleKey = 'style';
const _pipHatKey = 'pip.hat';
const _pipAwakeKey = 'pip.awake';
const _pipSleepyKey = 'pip.sleepy';
const _never = -1;
const _pairedKey = 'paired';
const _lastKey = 'last';
const _questionKey = 'question';
const _newsPrefix = 'news.';

String _encode(ChatNews news) =>
    '${news.at.millisecondsSinceEpoch}:${news.messageId ?? 0}';

/// Android reads this file before Flutter runs, so its keys and values are
/// known to `BubbleMemory` too.
SharedPreferencesAsync openAssistantFile() => SharedPreferencesAsync(
  options: const SharedPreferencesAsyncAndroidOptions(
    backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
    originalSharedPreferencesOptions: AndroidSharedPreferencesStoreOptions(
      fileName: 'apollo.assistant',
    ),
  ),
);

final class SharedPreferencesAssistantBubble()
    implements AssistantBubbleRepository {
  final SharedPreferencesAsync _preferences = openAssistantFile();
  Set<String> _reported = const {};
  Future<void> _changes = Future.value();

  @override
  Future<bool> isAlwaysShown() async =>
      await _preferences.getBool(_alwaysKey) ?? false;

  @override
  Future<void> setAlwaysShown({required bool shown}) =>
      _preferences.setBool(_alwaysKey, shown);

  @override
  Future<BubbleStyle> style() async =>
      BubbleStyle.values.asNameMap()[await _preferences.getString(_styleKey)] ??
      BubbleStyle.classic;

  @override
  Future<void> setStyle(BubbleStyle style) =>
      _preferences.setString(_styleKey, style.name);

  @override
  Future<PipHat> pipHat() async =>
      PipHat.values.asNameMap()[await _preferences.getString(_pipHatKey)] ??
      PipHat.none;

  @override
  Future<void> setPipHat(PipHat hat) =>
      _preferences.setString(_pipHatKey, hat.name);

  @override
  Future<PipBedtime> pipBedtime() async => (
    awake: await _minutes(_pipAwakeKey, defaultPipBedtime.awake),
    sleepy: await _minutes(_pipSleepyKey, defaultPipBedtime.sleepy),
  );

  Future<Duration?> _minutes(String key, Duration? usual) async =>
      switch (await _preferences.getInt(key)) {
        null => usual,
        _never => null,
        final minutes => Duration(minutes: minutes),
      };

  @override
  Future<void> setPipBedtime(PipBedtime bedtime) async {
    final (:awake, :sleepy) = bedtime;
    await _preferences.setInt(_pipAwakeKey, awake?.inMinutes ?? _never);
    await _preferences.setInt(_pipSleepyKey, sleepy?.inMinutes ?? _never);
  }

  @override
  Future<void> report(AssistantBubbleReport report) =>
      _changes = _changes.then((_) => _report(report));

  Future<void> _report(AssistantBubbleReport report) async {
    final (:news, :lastChat, :needsAnswer, :complete) = report;
    final stored = await _preferences.getAll();
    if (stored[_pairedKey] != true) {
      await _preferences.setBool(_pairedKey, true);
    }
    if (lastChat == null) {
      await _preferences.remove(_lastKey);
    } else if (stored[_lastKey] != lastChat) {
      await _preferences.setString(_lastKey, lastChat);
    }
    if (needsAnswer == false) {
      await _preferences.remove(_questionKey);
    } else if (needsAnswer == true && stored[_questionKey] != lastChat) {
      await _preferences.setString(_questionKey, lastChat!);
    }
    for (final MapEntry(key: id, value: item) in news.entries) {
      final key = '$_newsPrefix$id';
      final value = _encode(item);
      // A push can be ahead of Apollo until it is up to date again.
      if (stored[key] == value || (!complete && stored.containsKey(key))) {
        continue;
      }
      await _preferences.setString(key, value);
    }
    for (final key in stored.keys.where((key) => key.startsWith(_newsPrefix))) {
      final id = key.substring(_newsPrefix.length);
      if (!news.containsKey(id) && (complete || _reported.contains(id))) {
        await _preferences.remove(key);
      }
    }
    _reported = news.keys.toSet();
  }

  @override
  Future<void> addNews(String conversationId, ChatNews news) =>
      _preferences.setString('$_newsPrefix$conversationId', _encode(news));

  @override
  Future<void> markRead(String conversationId, int throughId) async {
    final key = '$_newsPrefix$conversationId';
    final stored = await _preferences.getString(key);
    if (stored == null) return;
    final messageId = int.parse(stored.substring(stored.indexOf(':') + 1));
    if (messageId <= throughId) await _preferences.remove(key);
  }

  @override
  Future<void> markAnswered(String conversationId) async {
    await markRead(conversationId, 0);
    if (await _preferences.getString(_questionKey) == conversationId) {
      await _preferences.remove(_questionKey);
    }
  }

  @override
  Future<void> forgetChats() => _changes = _changes.then((_) async {
    final stored = await _preferences.getKeys();
    for (final key in stored) {
      if (const {_pairedKey, _lastKey, _questionKey}.contains(key) ||
          key.startsWith(_newsPrefix)) {
        await _preferences.remove(key);
      }
    }
    _reported = const {};
  });
}
