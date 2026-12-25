import 'dart:async';
import 'dart:collection';

import 'package:apollo/live/domain/conversation_pause.dart';
import 'package:apollo/live/domain/delivery_rules.dart';
import 'package:apollo/live/domain/given_news.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// Has the voice tell the user what Hermes sends during one call, one thing at
/// a time and only when nobody talks. Create it before the call starts.
final class NewsDelivery {
  new({
    required this._call,
    required this._voice,
    required this._judge,
    required this._startTimer,
    this._rules = const DeliveryRules(),
  }) : _pause = ConversationPause(startTimer: _startTimer, rules: _rules) {
    _subscriptions = [
      _call.events.listen(_onEvent, onDone: () => unawaited(_onEnd())),
      _call.states.listen(_followHold),
      _voice.microphoneLevel.listen(
        (level) => _pause.hearMicrophone(_hearsUser ? level : 0),
      ),
    ];
  }

  final LiveCall _call;
  final VoiceCall _voice;
  final TellingJudge _judge;
  final Timer Function(Duration, void Function()) _startTimer;
  final DeliveryRules _rules;
  final ConversationPause _pause;
  late final List<StreamSubscription<void>> _subscriptions;

  final _reports = StreamController<NewsReport>.broadcast();
  final _knownIds = <String>{};
  final _queue = Queue<News>();
  final _earlyNotes = <String>[];
  final _settled = <GivenNews>[];
  GivenNews? _outstanding;
  Future<bool>? _judgement;
  bool _wasAnswered = false;
  bool _isOnHold = false;
  bool _isSilenced = false;
  bool _wasTurnSilenced = false;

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

  /// Whether anything still has to be told.
  bool get hasNews => _queue.isNotEmpty || _outstanding?.isWithdrawn == false;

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

  /// For news the user has answered or decided in the chat, for what Hermes
  /// took back, and for a deleted chat. It is not reported.
  void withdraw(String newsId) {
    _queue.removeWhere((news) => news.id == newsId);
    _noteSettled(newsId);
    _settled.removeWhere((given) => given.news.id == newsId);
    final outstanding = _outstanding;
    if (outstanding?.news.id == newsId) outstanding?.isWithdrawn = true;
    _silenceSettledApproval();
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
          note(
            'The user has already dealt with the approval, so do not mention '
            'it again.',
          );
        case NewsKind.result || NewsKind.failure || NewsKind.unrequested:
      }
    }
  }

  /// The voice says what it was asked to, whatever it hears later. Asking for
  /// an approval that was just given would only confuse the user.
  void _silenceSettledApproval() {
    final outstanding = _outstanding;
    final isSettled =
        outstanding != null &&
        outstanding.isWithdrawn &&
        outstanding.news.kind == NewsKind.approval;
    final isStillTalking = _isSilenced && _pause.isVoiceTalking;
    final silenced = !_wasAnswered && (isSettled || isStillTalking);
    if (silenced == _isSilenced) return;
    _isSilenced = silenced;
    _wasTurnSilenced |= silenced;
    _call.setSilenced(silenced: silenced).ignore();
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
    _judgement = null;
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
    _silenceSettledApproval();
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
      case UserStartedSpeaking():
        _onUserSpoke();
      case UserSaid(isFinal: false, :final turnId, :final text):
        _onUserSpoke();
        if (_isOnHold) return;
        _outstanding?.record(turnId, (
          isUser: true,
          text: text,
          isCutOff: false,
        ));
      case VoiceSaid():
        _onVoiceSaid(event);
      case _:
    }
    _silenceSettledApproval();
  }

  /// The voice may be cut off before it has said a word, and then its turn has
  /// no text that would show it.
  void _onUserSpoke() {
    _hasUserSpoken = true;
    _wasAnswered = true;
    final outstanding = _outstanding;
    if (outstanding == null || !_pause.isVoiceTalking) return;
    if (outstanding.isBeingFinished) outstanding.isPartlyHeard = true;
  }

  void _onVoiceSaid(VoiceSaid said) {
    if (said.turnId != _turnId) {
      _turnId = said.turnId;
      _mayTurnBeAnswer = _hasUserSpoken;
      _hasUserSpoken = false;
      _wasTurnSilenced = _isSilenced;
    }
    if (_isOnHold) return;
    final outstanding = _outstanding;
    final isLate = said.turnId == _turnIdBeforeTelling;
    if (_wasTurnSilenced) {
      final isOver = said.turn != VoiceTurn.ongoing;
      if (outstanding != null && !isLate && isOver) {
        _settle(outstanding, NewsOutcome.leftUnread);
      }
      return;
    }
    final isCutOff = said.turn == VoiceTurn.cutOff;
    if (!isLate) {
      outstanding?.record(said.turnId, (
        isUser: false,
        text: said.text,
        isCutOff: isCutOff,
      ));
    }
    if (said.turn == VoiceTurn.ongoing) return;
    final words = longWordsOf(said.text);
    if (outstanding == null || isLate) {
      if (said.turn == VoiceTurn.finished) _findToldLate(words);
      return;
    }
    outstanding.hear(words);
    final wasInterrupted = isCutOff || _hasUserSpoken;
    final inSilence =
        !wasInterrupted && !_mayTurnBeAnswer && !outstanding.wasInterrupted;
    if (inSilence && _wasToldInSilence(outstanding, words)) {
      _settle(outstanding, NewsOutcome.told);
      return;
    }
    if (said.turn == VoiceTurn.finished) _findToldLate(words);
    if (wasInterrupted &&
        (outstanding.isBeingFinished || outstanding.shareIn(words) != 0)) {
      outstanding.isPartlyHeard = true;
    }
    _pause.waitFor(_rules.retryPause, () => _onNotTold(outstanding));
    unawaited(_settleOnceTold(outstanding));
  }

  Future<void> _settleOnceTold(GivenNews given) async {
    if (!given.startJudgement()) return;
    final wasTold = await (_judgement = _judgeInTime(given));
    if (wasTold && !_hasEnded && identical(_outstanding, given)) {
      _settle(given, NewsOutcome.told);
    }
  }

  Future<bool> _judgeInTime(GivenNews given) async {
    final late = Completer<bool?>();
    final timer = _startTimer(_rules.longestJudgement, late.complete);
    final verdict = await Future.any([
      _judge.wasTold(
        given.excerpt,
        isSummary: given.isSummary,
        said: given.said,
      ),
      late.future,
    ]);
    timer.cancel();
    return verdict ?? false;
  }

  /// The voice had hardly another reason to speak, so little of the news is
  /// enough.
  bool _wasToldInSilence(GivenNews given, Set<String> words) {
    final share = given.shareIn(words);
    final shareHeard = given.shareHeard;
    if (share == null || shareHeard == null) {
      return !_settled.any((other) => _isAbout(other, words));
    }
    final needed = given.isSummary
        ? _rules.toldShareOfSummary
        : _rules.toldShare;
    if (shareHeard >= needed) return true;
    return share > 0 &&
        shareHeard >= _rules.toldShareInSilence &&
        !_isAboutOther(given, words);
  }

  bool _isAbout(GivenNews given, Set<String> words) =>
      (given.shareIn(words) ?? 0) >= _rules.toldShare;

  /// Two results can share a name, so the words must fit this one better than
  /// any other that they are enough for.
  bool _isAboutOther(GivenNews given, Set<String> words) =>
      [..._settled, ?_outstanding].any(
        (other) =>
            other != given &&
            other.couldBeToldBy(words) &&
            other.countIn(words) >= given.countIn(words),
      );

  void _findToldLate(Set<String> words) {
    for (final given in _settled) {
      if (given.outcome == NewsOutcome.told) continue;
      if (!_isAbout(given, words) || _isAboutOther(given, words)) continue;
      given.outcome = NewsOutcome.told;
      _noteRest(given);
      _report(given.news, NewsOutcome.told);
    }
  }

  Future<void> _onEnd() async {
    _pause.dispose();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    final outstanding = _outstanding;
    if (outstanding != null && !outstanding.isWithdrawn) {
      final wasTold = await _judgement ?? false;
      _report(
        outstanding.news,
        wasTold ? NewsOutcome.told : NewsOutcome.leftUnread,
      );
    }
    for (final news in _queue) {
      _report(news, NewsOutcome.leftUnread);
    }
    unawaited(_reports.close());
  }
}
