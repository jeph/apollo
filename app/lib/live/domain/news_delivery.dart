import 'dart:async';
import 'dart:collection';

import 'package:apollo/live/domain/conversation_pause.dart';
import 'package:apollo/live/domain/delivery_rules.dart';
import 'package:apollo/live/domain/given_news.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// Has the voice tell the user what Hermes sends during one call, one thing at
/// a time and only when nobody talks. Create it before the call starts.
final class NewsDelivery {
  new({
    required this._call,
    required this._voice,
    required Timer Function(Duration, void Function()) startTimer,
    this._rules = const DeliveryRules(),
  }) : _pause = ConversationPause(startTimer: startTimer, rules: _rules) {
    _subscriptions = [
      _call.events.listen(_onEvent, onDone: _onEnd),
      _voice.microphoneLevel.listen(
        (level) => _pause.hearMicrophone(_isMuted ? 0 : level),
      ),
    ];
  }

  final LiveCall _call;
  final VoiceCall _voice;
  final DeliveryRules _rules;
  final ConversationPause _pause;
  late final List<StreamSubscription<void>> _subscriptions;

  final _reports = StreamController<NewsReport>.broadcast();
  final _knownIds = <String>{};
  final _queue = Queue<News>();
  final _earlyNotes = <String>[];
  final _settled = <GivenNews>[];
  GivenNews? _outstanding;

  String? _turnId;
  String? _turnIdBeforeTelling;
  bool _hasUserSpoken = false;
  bool _mayTurnBeAnswer = false;

  /// Closes when the call ends, after reporting everything that wasn't told.
  Stream<NewsReport> get reports => _reports.stream;

  bool get _hasEnded => _call.state is LiveEnded;

  bool get _isReady => switch (_call.state) {
    LiveOngoing(:final phase) => phase != LivePhase.starting,
    _ => false,
  };

  bool get _isMuted => switch (_call.state) {
    LiveOngoing(:final isMuted) => isMuted,
    _ => false,
  };

  /// Add a result before [LiveCall.requestFinished], so that the bubble goes
  /// straight from one to the other. The same news is only told once.
  void add(News news) {
    if (_hasEnded || !_knownIds.add(news.id)) return;
    _queue.add(news);
    _showWhetherResultIsNext();
    _waitForGap();
  }

  /// For progress. The voice knows it at once, and only tells it when asked.
  void note(String text) {
    if (_hasEnded) return;
    if (_isReady) {
      unawaited(_voice.note(text));
      return;
    }
    _earlyNotes.add(text);
  }

  /// For news the user has read, answered or decided in the chat, and for what
  /// Hermes took back. It is not reported.
  void withdraw(String newsId) {
    _queue.removeWhere((news) => news.id == newsId);
    _settled.removeWhere((given) => given.news.id == newsId);
    final outstanding = _outstanding;
    if (outstanding?.news.id == newsId) outstanding?.isWithdrawn = true;
    _showWhetherResultIsNext();
    _waitForGap();
  }

  void _showWhetherResultIsNext() =>
      _call.setResultNext(isNext: _queue.isNotEmpty);

  void _waitForGap() {
    if (_outstanding != null || !_isReady) return;
    if (_queue.isEmpty) {
      _pause.stopWaiting();
      return;
    }
    _pause.waitFor(_rules.gap, _tellNext);
  }

  void _tellNext() {
    final next = GivenNews(_queue.removeFirst(), _rules);
    _outstanding = next;
    _showWhetherResultIsNext();
    _tell(next, TellingReason.isNew);
  }

  /// The voice had time to answer the user before this, so its next turn is
  /// about the news.
  void _tell(GivenNews given, TellingReason reason) {
    _hasUserSpoken = false;
    _turnIdBeforeTelling = _turnId;
    unawaited(_voice.say(given.tell(reason)));
    _pause.waitFor(_rules.skippedAfter, () => _onNotTold(given));
  }

  void _onNotTold(GivenNews given) {
    final reason = given.nextReason;
    if (reason == null) {
      _settle(given, NewsOutcome.leftUnread);
      return;
    }
    _tell(given, reason);
  }

  void _settle(GivenNews given, NewsOutcome outcome) {
    _outstanding = null;
    given.outcome = outcome;
    if (outcome == NewsOutcome.told) _noteRest(given);
    if (!given.isWithdrawn) {
      _settled.add(given);
      _report(given.news, outcome);
    }
    _waitForGap();
  }

  void _noteRest(GivenNews given) =>
      unawaited(_voice.noteRest(given.lastTelling));

  void _report(News news, NewsOutcome outcome) =>
      _reports.add((newsId: news.id, outcome: outcome));

  void _onEvent(VoiceEvent event) {
    _pause.hear(event);
    switch (event) {
      case CallReady():
        for (final text in _earlyNotes) {
          unawaited(_voice.note(text));
        }
        _earlyNotes.clear();
        _waitForGap();
      case UserStartedSpeaking() || UserSaid(isFinal: false):
        _hasUserSpoken = true;
        _onUserSpoke();
      case VoiceSaid():
        _onVoiceSaid(event);
      case _:
    }
  }

  /// The voice may be cut off before it has said a word, and then its turn has
  /// no text that would show it.
  void _onUserSpoke() {
    final outstanding = _outstanding;
    if (outstanding == null || !_pause.isVoiceTalking) return;
    if (outstanding.isBeingFinished) outstanding.isPartlyHeard = true;
  }

  void _onVoiceSaid(VoiceSaid said) {
    if (said.turnId != _turnId) {
      _turnId = said.turnId;
      _mayTurnBeAnswer = _hasUserSpoken;
      _hasUserSpoken = false;
    }
    if (said.turn == VoiceTurn.ongoing) return;
    final words = longWordsOf(said.text);
    final wasInterrupted = said.turn == VoiceTurn.cutOff || _hasUserSpoken;
    final outstanding = _outstanding;
    if (outstanding == null || said.turnId == _turnIdBeforeTelling) {
      _findToldLate(words);
      return;
    }
    outstanding.hear(words);
    if (_wasTold(outstanding, said.turn, words, wasInterrupted)) {
      _settle(outstanding, NewsOutcome.told);
      return;
    }
    _findToldLate(words);
    if (wasInterrupted &&
        (outstanding.isBeingFinished || outstanding.shareIn(words) != 0)) {
      outstanding.isPartlyHeard = true;
    }
    _pause.waitFor(_rules.retryPause, () => _onNotTold(outstanding));
  }

  /// When the user was silent, the voice had hardly another reason to speak, so
  /// little of the news is enough. Otherwise most of it must be there.
  bool _wasTold(
    GivenNews given,
    VoiceTurn turn,
    Set<String> words,
    bool wasInterrupted,
  ) {
    final wasUserSilent = !_mayTurnBeAnswer && !wasInterrupted;
    final share = given.shareIn(words);
    final shareHeard = given.shareHeard;
    if (share == null || shareHeard == null) {
      return wasUserSilent && !_settled.any((other) => _isAbout(other, words));
    }
    final needed = given.isSummary && turn == VoiceTurn.finished
        ? _rules.toldShareOfSummary
        : _rules.toldShare;
    if (shareHeard >= needed) return true;
    return wasUserSilent &&
        share > 0 &&
        shareHeard >= _rules.toldShareInSilence &&
        _settled.every((other) => (other.shareIn(words) ?? 0) <= share);
  }

  bool _isAbout(GivenNews given, Set<String> words) =>
      (given.shareIn(words) ?? 0) >= _rules.toldShare;

  void _findToldLate(Set<String> words) {
    for (final given in _settled) {
      if (given.outcome == NewsOutcome.told) continue;
      if (!_isAbout(given, words)) continue;
      given.outcome = NewsOutcome.told;
      _noteRest(given);
      _report(given.news, NewsOutcome.told);
    }
  }

  void _onEnd() {
    _pause.dispose();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    final outstanding = _outstanding;
    if (outstanding != null && !outstanding.isWithdrawn) {
      _report(outstanding.news, NewsOutcome.leftUnread);
    }
    for (final news in _queue) {
      _report(news, NewsOutcome.leftUnread);
    }
    unawaited(_reports.close());
  }
}
