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
      _call.states.listen(_followHold),
      _voice.microphoneLevel.listen(
        (level) => _pause.hearMicrophone(_hearsUser ? level : 0),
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
  bool _wasAnswered = false;
  bool _isOnHold = false;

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

  bool get _hearsUser => switch (_call.state) {
    LiveOngoing(:final hearsUser) => hearsUser,
    _ => false,
  };

  /// Whether what the voice says now is probably news. Once the user has said
  /// something, it is more likely the answer to that.
  bool get isTelling => _outstanding != null && !_wasAnswered;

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
    _noteSettled(newsId);
    _settled.removeWhere((given) => given.news.id == newsId);
    final outstanding = _outstanding;
    if (outstanding?.news.id == newsId) outstanding?.isWithdrawn = true;
    _showWhetherResultIsNext();
    _waitForGap();
  }

  /// The voice would otherwise go on asking.
  void _noteSettled(String newsId) {
    final known = [
      ..._settled,
      ?_outstanding,
    ].where((given) => given.news.id == newsId && !given.isWithdrawn);
    for (final GivenNews(:news) in known) {
      switch (news.kind) {
        case NewsKind.question:
          note(
            'This question is settled, so do not ask it again: ${news.text}',
          );
        case NewsKind.approval:
          note('The approval Hermes was waiting for is settled.');
        case NewsKind.result || NewsKind.failure || NewsKind.unrequested:
      }
    }
  }

  void _showWhetherResultIsNext() =>
      _call.setResultNext(isNext: _queue.isNotEmpty);

  void _waitForGap() {
    if (_outstanding != null || !_isReady || _isOnHold) return;
    if (_queue.isEmpty) {
      _pause.stopWaiting();
      return;
    }
    _pause.waitFor(_rules.gap, _tellNext);
  }

  /// Nobody hears the voice meanwhile, so what it was telling is told again.
  void _followHold(LiveState state) {
    final isOnHold = state is LiveOngoing && state.isOnHold;
    if (isOnHold == _isOnHold) return;
    _isOnHold = isOnHold;
    final outstanding = _outstanding;
    if (isOnHold) {
      _pause.stopWaiting();
    } else if (outstanding == null) {
      _waitForGap();
    } else {
      _turnIdBeforeTelling = _turnId;
      _pause.waitFor(_rules.retryPause, () => _tellMissed(outstanding));
    }
  }

  void _tellMissed(GivenNews given) {
    if (given.isWithdrawn) return _settle(given, NewsOutcome.leftUnread);
    _tell(given, given.lastTelling.reason);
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
    _wasAnswered = false;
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
        _wasAnswered = true;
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
    if (said.turn == VoiceTurn.ongoing || _isOnHold) return;
    final words = longWordsOf(said.text);
    final wasInterrupted = said.turn == VoiceTurn.cutOff || _hasUserSpoken;
    final outstanding = _outstanding;
    if (outstanding == null || said.turnId == _turnIdBeforeTelling) {
      if (said.turn == VoiceTurn.finished) _findToldLate(words);
      return;
    }
    outstanding.hear(words);
    if (said.turn == VoiceTurn.finished) {
      if (_wasTold(outstanding, words, wasInterrupted: wasInterrupted)) {
        _settle(outstanding, NewsOutcome.told);
        return;
      }
      _findToldLate(words);
    }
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
    Set<String> words, {
    required bool wasInterrupted,
  }) {
    final wasUserSilent = !_mayTurnBeAnswer && !wasInterrupted;
    final share = given.shareIn(words);
    final shareHeard = given.shareHeard;
    if (share == null || shareHeard == null) {
      return wasUserSilent &&
          !given.isPartlyHeard &&
          !_settled.any((other) => _isAbout(other, words));
    }
    final isAboutOther = _settled.any(
      (other) => (other.shareIn(words) ?? 0) > share,
    );
    if (isAboutOther && !wasUserSilent) return false;
    if (wasInterrupted || given.wasInterrupted) {
      return _wasToldDespiteInterruption(given, share, shareHeard);
    }
    final needed = given.isSummary
        ? _rules.toldShareOfSummary
        : _rules.toldShare;
    if (shareHeard >= needed) return true;
    return wasUserSilent &&
        share > 0 &&
        shareHeard >= _rules.toldShareInSilence &&
        !isAboutOther;
  }

  /// What the user interrupted is lost when the voice goes on after it. A
  /// summary leaves things out anyway, so only the voice can finish it: in one
  /// go, or when it is asked to.
  bool _wasToldDespiteInterruption(
    GivenNews given,
    double share,
    double shareHeard,
  ) {
    if (share == 0) return false;
    if (!given.isSummary) return given.isHeardWithoutGap;
    final shareOfSummary = given.isBeingFinished ? shareHeard : share;
    return shareOfSummary >= _rules.toldShareOfSummary;
  }

  bool _isAbout(GivenNews given, Set<String> words) =>
      (given.shareIn(words) ?? 0) >= _rules.toldShare;

  /// Two results can share a name, so only the words of no other one count.
  void _findToldLate(Set<String> words) {
    for (final given in _settled) {
      if (given.outcome == NewsOutcome.told) continue;
      final others = {
        for (final other in [..._settled, ?_outstanding])
          if (other != given) ...other.ownWords,
      };
      if (!_isAbout(given, words.difference(others))) continue;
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
