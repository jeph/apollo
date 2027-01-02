import 'dart:async';

import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/birthday.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';
import 'package:apollo/storage/data/optional_minutes.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

const _alwaysKey = 'always';
const _pipHatKey = 'pip.hat';
const _pipHatChangedKey = 'pip.hat.changed';
const _pipHatEveryKey = 'pip.hat.every';
const _pipHatLeftOutKey = 'pip.hat.leftOut';
const _pipHatHolidaysKey = 'pip.hat.holidays';
const _pipHatBirthdayKey = 'pip.hat.birthday';
const _pipAwakeKey = 'pip.awake';
const _pipSleepyKey = 'pip.sleepy';
const _pairedKey = 'paired';
const _pinnedKey = 'pinned';
const _lastKey = 'last';
const _questionKey = 'question';
const _newsPrefix = 'news.';

String _encode(ChatNews news) =>
    '${news.at.millisecondsSinceEpoch}:${news.messageId ?? 0}';

/// As Java's `MonthDay` has it, such as `--03-07`.
Birthday _decodeBirthday(String stored) => (
  month: int.parse(stored.substring(2, 4)),
  day: int.parse(stored.substring(5)),
);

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
  final _stored = StreamController<void>.broadcast();
  Set<String> _reported = const {};
  Future<void> _reports = Future.value();

  @override
  Stream<void> get changes => _stored.stream;

  Future<void> _store(Future<void> Function() change) async {
    await change();
    _stored.add(null);
  }

  @override
  Future<BubbleNews> news() async {
    final stored = await _preferences.getAll();
    final last = stored[_lastKey];
    if (last != null && stored[_questionKey] == last) return .question;
    return stored.keys.any((key) => key.startsWith(_newsPrefix))
        ? .something
        : .none;
  }

  @override
  Future<bool> stays() async =>
      (await isAlwaysShown() || await _isPinned()) &&
      (await _preferences.getBool(_pairedKey) ?? false);

  Future<bool> _isPinned() async =>
      await _preferences.getBool(_pinnedKey) ?? false;

  @override
  Future<void> setPinned({required bool pinned}) async {
    if (await _isPinned() == pinned) return;
    await _store(() => _preferences.setBool(_pinnedKey, pinned));
  }

  @override
  Future<bool> isAlwaysShown() async =>
      await _preferences.getBool(_alwaysKey) ?? false;

  @override
  Future<void> setAlwaysShown({required bool shown}) =>
      _store(() => _preferences.setBool(_alwaysKey, shown));

  @override
  Future<PipHat> pipHat() async =>
      PipHat.values.asNameMap()[await _preferences.getString(_pipHatKey)] ??
      PipHat.none;

  @override
  Future<void> setPipHat(PipHat hat) =>
      _store(() => _preferences.setString(_pipHatKey, hat.name));

  @override
  Future<DateTime?> pipHatChanged() async =>
      switch (await _preferences.getInt(_pipHatChangedKey)) {
        null => null,
        final time => DateTime.fromMillisecondsSinceEpoch(time, isUtc: true),
      };

  @override
  Future<void> changePipHat(PipHat hat, {required DateTime at}) =>
      _store(() async {
        await _preferences.setString(_pipHatKey, hat.name);
        await _preferences.setInt(_pipHatChangedKey, at.millisecondsSinceEpoch);
      });

  @override
  Future<PipHatRotation> pipHatRotation() async {
    final hats = PipHat.values.asNameMap();
    final leftOut = await _preferences.getString(_pipHatLeftOutKey) ?? '';
    return (
      every: await _preferences.getMinutes(
        _pipHatEveryKey,
        usual: defaultPipHatRotation.every,
      ),
      leftOut: {for (final name in leftOut.split(',')) ?hats[name]},
    );
  }

  @override
  Future<void> setPipHatRotation(PipHatRotation rotation) => _store(() async {
    final (:every, :leftOut) = rotation;
    await _preferences.setString(
      _pipHatLeftOutKey,
      leftOut.map((hat) => hat.name).join(','),
    );
    await _preferences.setMinutes(_pipHatEveryKey, every);
  });

  @override
  Future<bool> overridesHatOnHolidays() async =>
      await _preferences.getBool(_pipHatHolidaysKey) ?? false;

  @override
  Future<void> setOverridesHatOnHolidays({required bool overrides}) =>
      _store(() => _preferences.setBool(_pipHatHolidaysKey, overrides));

  @override
  Future<Birthday?> birthday() async =>
      switch (await _preferences.getString(_pipHatBirthdayKey)) {
        null => null,
        final stored => _decodeBirthday(stored),
      };

  @override
  Future<void> setBirthday(Birthday? birthday) => _store(
    () => birthday == null
        ? _preferences.remove(_pipHatBirthdayKey)
        : _preferences.setString(_pipHatBirthdayKey, encodeBirthday(birthday)),
  );

  @override
  Future<PipBedtime> pipBedtime() async => (
    awake: await _preferences.getMinutes(
      _pipAwakeKey,
      usual: defaultPipBedtime.awake,
    ),
    sleepy: await _preferences.getMinutes(
      _pipSleepyKey,
      usual: defaultPipBedtime.sleepy,
    ),
  );

  @override
  Future<void> setPipBedtime(PipBedtime bedtime) => _store(() async {
    final (:awake, :sleepy) = bedtime;
    await _preferences.setMinutes(_pipAwakeKey, awake);
    await _preferences.setMinutes(_pipSleepyKey, sleepy);
  });

  @override
  Future<void> report(AssistantBubbleReport report) =>
      _reports = _reports.then((_) => _store(() => _report(report)));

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
  Future<void> addNews(String conversationId, ChatNews news) => _store(
    () => _preferences.setString('$_newsPrefix$conversationId', _encode(news)),
  );

  @override
  Future<void> markRead(String conversationId, int throughId) async {
    final key = '$_newsPrefix$conversationId';
    final stored = await _preferences.getString(key);
    if (stored == null) return;
    final messageId = int.parse(stored.substring(stored.indexOf(':') + 1));
    if (messageId <= throughId) await _store(() => _preferences.remove(key));
  }

  @override
  Future<void> markAnswered(String conversationId) async {
    await markRead(conversationId, 0);
    if (await _preferences.getString(_questionKey) == conversationId) {
      await _store(() => _preferences.remove(_questionKey));
    }
  }

  @override
  Future<void> forgetChats() =>
      _reports = _reports.then((_) => _store(_forgetChats));

  Future<void> _forgetChats() async {
    final stored = await _preferences.getKeys();
    for (final key in stored) {
      if (key.startsWith(_newsPrefix) ||
          const {
            _pairedKey,
            _pinnedKey,
            _lastKey,
            _questionKey,
          }.contains(key)) {
        await _preferences.remove(key);
      }
    }
    _reported = const {};
  }
}
