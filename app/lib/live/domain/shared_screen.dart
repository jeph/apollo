import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/screen_reader.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/voice_call.dart';

/// Leaves room for a few questions, which are always looked at, below 15 looks
/// a minute.
const _maxLooksBeforeNote = 12;
const _lookPeriod = Duration(minutes: 1);

/// The voice should ask only once, and again when the user brings it up. The
/// app can't tell these apart, so it puts an end to it here.
const _maxRefusals = 2;

/// The user's screen in one call, from Android's question to the end. Keeps the
/// voice informed about it and answers questions from it.
final class SharedScreen {
  new({
    required LiveScreen screen,
    required this._voice,
    required this._startTimer,
    required this._isAnswering,
    required this._onActivity,
    required this._onChanged,
    required this._onProblem,
  }) : _share = screen.share,
       _quickLook = QuickLook(screen.reader);

  final ScreenShare _share;
  final QuickLook _quickLook;
  final VoiceCall _voice;
  final Timer Function(Duration, void Function()) _startTimer;

  /// Whether the user still waits for an answer. The voice would answer from a
  /// new note as well, so the note comes after that.
  final bool Function() _isAnswering;

  /// Something has changed on the screen, or in whether it is shared.
  final void Function() _onActivity;
  final void Function() _onChanged;
  final void Function(SharingProblem problem) _onProblem;

  StreamSubscription<ScreenShareEvent>? _events;
  ScreenSharing _state = const NotSharing();
  Completer<void> _answered = Completer();
  Completer<void> _ended = Completer();
  int _refusals = 0;

  bool _isCallReady = false;
  bool _isOnHold = false;
  ScreenReport? _lastReport;

  /// What the voice was told last.
  ScreenReport? _toldReport;

  /// Waits until there may be another look.
  Uint8List? _unread;

  /// The voice can still read from it when the screen has moved on.
  String? _note;
  int _recentLooks = 0;

  ScreenSharing get state => _state;

  /// Null while the user neither shares the screen nor is asked to.
  ScreenInCall? get inCall => _state is NotSharing ? null : (note: _note);

  /// Asks for Android's permission first.
  void start() {
    if (_events != null) return;
    _answered = Completer();
    _ended = Completer();
    _become(const AskingToShare());
    _events = _share.share().listen(_onEvent);
  }

  void stop() => _end(const NotSharing());

  /// The voice has asked the user to show the screen.
  void startForVoice() {
    if (_mayVoiceAsk) start();
  }

  bool get _mayVoiceAsk =>
      _refusals < _maxRefusals &&
      switch (_state) {
        NotSharing(problem: final problem?) => switch (problem) {
          SharingProblem.notSignedIn ||
          SharingProblem.usedUp ||
          SharingProblem.pluginTooOld => false,
          SharingProblem.unavailable || SharingProblem.screenshot => true,
        },
        NotSharing() || AskingToShare() || Sharing() => true,
      };

  /// Before this, the voice can't be told anything.
  void onCallReady() {
    _isCallReady = true;
    catchUp();
  }

  /// The screen shows a phone call then, and nobody hears the voice.
  void setOnHold({required bool isOnHold}) {
    if (isOnHold == _isOnHold) return;
    _isOnHold = isOnHold;
    catchUp();
    unawaited(_describe());
  }

  /// [needsScreen] is whether the voice has asked the user to show the screen
  /// for this question.
  Future<LookAnswer> answer(
    String question, {
    required bool needsScreen,
  }) async {
    if (needsScreen) {
      if (_refusals >= _maxRefusals) return const NotShown();
      if (!_mayVoiceAsk) return const ForHermes();
      start();
      await _answered.future;
      if (_state == const NotSharing()) return const NotShown();
    }
    if (_state is! Sharing || _isOnHold) return const ForHermes();
    return await Future.any([
      _look(question),
      _ended.future.then((_) => const ForHermes()),
    ]);
  }

  Future<LookAnswer> _look(String question) async {
    final screen = await _share.look().timeout(
      lookPatience,
      onTimeout: () => null,
    );
    if (screen is! ScreenPicture) return const ForHermes();
    _countLook();
    final answer = await _quickLook.answer(question, screen.jpeg);
    if (answer is ForHermes) _endIfLasting(answer.problem);
    return answer;
  }

  void _onEvent(ScreenShareEvent event) {
    _onActivity();
    switch (event) {
      case ScreenShareStarted():
        _become(const Sharing());
        _report(const ScreenShared());
        _answered.complete();
      case ScreenShareRefused(reason: ScreenShareRefusal.declined):
        _refusals++;
        _report(const ScreenNotShared());
        stop();
      case ScreenShareRefused():
        _end(const NotSharing(problem: SharingProblem.unavailable));
      case ScreenChanged():
        _forgetPictures();
        if (_lastReport is ScreenDescribed || _lastReport is ScreenOutOfSight) {
          _report(const ScreenMovedOn());
        }
      case ScreenPicture(:final jpeg):
        _become(const Sharing());
        _unread = jpeg;
        unawaited(_describe());
      case ScreenUnseen(:final obstacle):
        _forgetPictures();
        _become(Sharing(obstacle: obstacle));
        _report(ScreenOutOfSight(obstacle));
      case ScreenShareEnded(ending: ScreenShareEnding.screenshot):
        _end(const NotSharing(problem: SharingProblem.screenshot));
      case ScreenShareEnded():
        stop();
    }
  }

  Future<void> _describe() async {
    final jpeg = _unread;
    if (jpeg == null || _isOnHold) return;
    if (_recentLooks >= _maxLooksBeforeNote) return;
    _unread = null;
    _countLook();
    switch (await _quickLook.describe(jpeg)) {
      case NoteTaken(:final text):
        _note = text;
        _report(ScreenDescribed(text));
      case NoNote(:final problem):
        _endIfLasting(problem);
    }
  }

  void _countLook() {
    _recentLooks++;
    _startTimer(_lookPeriod, () {
      _recentLooks--;
      unawaited(_describe());
    });
  }

  void _forgetPictures() {
    _unread = null;
    _quickLook.forgetPictures();
  }

  /// The next picture would fail in the same way.
  void _endIfLasting(LookProblem? problem) {
    final lasting = switch (problem) {
      LookProblem.notSignedIn => SharingProblem.notSignedIn,
      LookProblem.usedUp => SharingProblem.usedUp,
      LookProblem.pluginTooOld => SharingProblem.pluginTooOld,
      LookProblem.tooSlow || LookProblem.unavailable || null => null,
    };
    if (lasting != null) _end(NotSharing(problem: lasting));
  }

  void _end(NotSharing next) {
    if (_events == null) return;
    unawaited(_events?.cancel());
    _events = null;
    _forgetPictures();
    _note = null;
    if (_state is Sharing) _report(const ScreenNoLongerShared());
    _become(next);
    if (!_answered.isCompleted) _answered.complete();
    _ended.complete();
    if (next.problem case final problem?) _onProblem(problem);
  }

  void _report(ScreenReport report) {
    _lastReport = report;
    if (_mayTell(report)) _tell(report);
  }

  bool _mayTell(ScreenReport report) =>
      _isListening && (report is! ScreenDescribed || !_isAnswering());

  bool get _isListening => _isCallReady && !_isOnHold;

  /// Tells only the newest of what the voice has missed.
  void catchUp() {
    final report = _lastReport;
    if (report == null || report == _toldReport || !_isListening) return;
    final knowsSharing = switch (_toldReport) {
      null || ScreenNotShared() || ScreenNoLongerShared() => false,
      _ => true,
    };
    if (!knowsSharing && _state is! Sharing) return;
    if (!knowsSharing && report is! ScreenShared) _tell(const ScreenShared());
    if (_mayTell(report)) _tell(report);
  }

  void _tell(ScreenReport report) {
    _toldReport = report;
    unawaited(_voice.noteScreen(report));
  }

  void _become(ScreenSharing next) {
    if (next == _state) return;
    _state = next;
    _onChanged();
  }
}
