import 'dart:async';

import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/news_delivery.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/shared_screen.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';

/// What the user allows Hermes on this phone at the moment.
typedef PhoneAccess = ({bool canShowScreen, bool canControlPhone});

/// A step of hanging up takes a second, or six when the call was still
/// starting. The bubble must not stay on the screen for one that never ends.
const longestEndingStep = Duration(seconds: 8);

/// One Live call with everything around it: the microphone, the chat Hermes
/// answers in, and what the voice tells from there.
final class LiveSession {
  new({
    required this._microphone,
    required this._chat,
    required this._voice,
    required TellingJudge judge,
    required this._phoneAccess,
    required this._startTimer,
    required this._onChanged,
    required this._onRequestSent,
    required this._onStopAsked,
    required Duration? quietTime,
    LiveScreen? screen,
  }) {
    _call = LiveCall(
      voice: _voice,
      quietTime: quietTime,
      startTimer: _startTimer,
    );
    // Before the news, which settles what the voice was telling.
    _call.events.listen(_onVoiceEvent);
    _call.states.listen(_onState);
    _delivery = NewsDelivery(
      call: _call,
      voice: _voice,
      judge: judge,
      startTimer: _startTimer,
    );
    _reported = _delivery.reports.forEach((report) {
      _chat.report(report);
      _screen?.catchUp();
    });
    _screen = screen == null
        ? null
        : SharedScreen(
            screen: screen,
            voice: _voice,
            startTimer: _startTimer,
            isAnswering: () => _looking.isNotEmpty || _delivery.hasNews,
            onActivity: _call.noteActivity,
            onChanged: _onChanged,
            onProblem: _onSharingProblem,
          );
  }

  final LiveMicrophone _microphone;
  final LiveChat _chat;
  final VoiceCall _voice;
  final PhoneAccess Function() _phoneAccess;
  final Timer Function(Duration, void Function()) _startTimer;
  final void Function() _onChanged;

  /// Gets the ID of the message in the chat.
  final void Function(String messageId) _onRequestSent;
  final void Function() _onStopAsked;

  late final LiveCall _call;
  late final NewsDelivery _delivery;
  late final Future<void> _reported;

  /// Null when this phone can't share its screen.
  late final SharedScreen? _screen;
  StreamSubscription<LiveMicrophoneEvent>? _held;
  final _ended = Completer<CallEnd>();
  LiveApproval? _approval;
  PhoneTask? _phoneTask;

  /// The requests the screen may still answer.
  final _looking = <String>{};
  int _screenQuestions = 0;
  int _unshownQuestions = 0;
  int _sharingProblems = 0;

  String get conversationId => _chat.conversationId;

  LiveState get state => _call.state;

  LiveApproval? get approval => state is LiveOngoing ? _approval : null;

  PhoneTask? get phoneTask => _phoneTask;

  ScreenSharing get sharing => _screen?.state ?? const NotSharing();

  /// How loud the user is, from 0 to 1.
  Stream<double> get microphoneLevel => _voice.microphoneLevel;

  /// Completes once the call is over and the microphone is free, whatever went
  /// wrong on the way.
  Future<CallEnd> run() async {
    final events = _chat.events.listen(_onChatEvent);
    if (state is! LiveEnded) {
      _held = _microphone.hold().listen(_onMicrophoneEvent);
    }
    final end = await _ended.future;
    await _inTime(_call.hangUp);
    await _inTime(() async => await _held?.cancel());
    await _inTime(() => _reported);
    await events.cancel();
    await _inTime(_chat.close);
    return end;
  }

  /// Unmuting also takes the sound back from whatever interrupted the call. A
  /// phone call keeps it until it is over.
  void toggleMute() {
    final current = state;
    if (current is LiveEnded) return;
    final isOnHold = current is LiveOngoing && current.isOnHold;
    if (isOnHold) unawaited(_attempt(_microphone.resume));
    final muted = !isOnHold && !_isMuted;
    unawaited(_changeSound(() => _call.setMuted(muted: muted)));
  }

  bool get _isMuted => switch (state) {
    LiveIdle(:final isMuted) || LiveOngoing(:final isMuted) => isMuted,
    LiveEnded() => false,
  };

  void hangUp() => unawaited(_call.hangUp());

  /// Brings up Android's question, which nothing of Apollo may cover.
  void shareScreen() {
    if (state is LiveOngoing) _screen?.start();
  }

  void stopSharingScreen() => _screen?.stop();

  void answerApproval(String promptId, String choice) {
    final waiting = approval;
    if (waiting?.promptId != promptId || waiting!.isSubmitting) return;
    unawaited(_chat.answerApproval(promptId, choice));
  }

  void _onState(LiveState state) {
    if (state case LiveEnded(:final reason)) {
      _screen?.stop();
      _ended.complete(reason);
    }
    _screen?.setOnHold(isOnHold: state is LiveOngoing && state.isOnHold);
    _onChanged();
  }

  void _onMicrophoneEvent(LiveMicrophoneEvent event) {
    switch (event) {
      case LiveMicrophoneStarted():
        _call.start();
      case LiveMicrophoneRefused(:final reason):
        unawaited(_call.hangUp(MicrophoneRefused(reason)));
      case LiveMicrophoneInterrupted():
        unawaited(_changeSound(() => _call.setOnHold(onHold: true)));
      case LiveMicrophoneResumed():
        unawaited(_changeSound(() => _call.setOnHold(onHold: false)));
      case LiveHangUpRequested():
        hangUp();
    }
  }

  void _onVoiceEvent(VoiceEvent event) {
    _chat.hear(
      event,
      isTellingNews: _delivery.isTelling,
      screen: _screen?.inCall,
    );
    _screen?.catchUp();
    switch (event) {
      case CallReady():
        _screen?.onCallReady();
      case RequestHandedOver(:final id, :final text):
        unawaited(_handOver(id, text));
      case _:
        break;
    }
  }

  Future<void> _handOver(String requestId, String text) async {
    _looking.add(requestId);
    final (:canShowScreen, :canControlPhone) = _phoneAccess();
    final String? messageId;
    var isOnScreen = false;
    try {
      messageId = await _chat.handOver(
        requestId: requestId,
        text: text,
        canShowScreen: canShowScreen,
        canControlPhone: canControlPhone,
        lookFirst: (question, {required needsScreen}) async {
          final answer = await _lookFirst(question, needsScreen: needsScreen);
          isOnScreen = answer is SeenOnScreen;
          if (!isOnScreen) _stopLooking(requestId);
          return answer;
        },
      );
    } on Exception {
      _delivery.add(
        News(
          id: requestId,
          kind: NewsKind.failure,
          text: 'The request could not be passed on to Hermes.',
          request: text,
        ),
      );
      _call.requestFinished(requestId);
      _stopLooking(requestId);
      return;
    }
    if (!isOnScreen) _stopLooking(requestId);
    if (messageId != null) _onRequestSent(messageId);
  }

  /// After an answer from the screen has become news, so that a new note can't
  /// come in between.
  void _stopLooking(String requestId) {
    _looking.remove(requestId);
    _screen?.catchUp();
  }

  Future<LookAnswer> _lookFirst(
    String question, {
    required bool needsScreen,
  }) async {
    final answer = await _screen?.answer(question, needsScreen: needsScreen);
    if (answer is NotShown) {
      _delivery.add(
        News(
          id: 'unshown-${++_unshownQuestions}',
          kind: NewsKind.failure,
          text: "I can't see your screen, but you can tell me what's on it.",
          request: question,
        ),
      );
    }
    return answer ?? const ForHermes();
  }

  void _onScreenNeeded(String? question) {
    if (question == null) {
      _screen?.startForVoice();
      return;
    }
    final requestId = 'question-${++_screenQuestions}';
    _call.requestStarted(requestId);
    unawaited(_handOver(requestId, question));
  }

  void _onSharingProblem(SharingProblem problem) => _delivery.add(
    News(
      id: 'sharing-${++_sharingProblems}',
      kind: NewsKind.failure,
      text: switch (problem) {
        SharingProblem.notSignedIn =>
          "I can't see your screen, because Hermes isn't signed in to ChatGPT.",
        SharingProblem.usedUp =>
          "I can't see your screen any more, because your ChatGPT plan is used "
              'up for now.',
        SharingProblem.pluginTooOld =>
          "I can't see your screen, because the Apollo plugin in Hermes needs "
              'an update.',
        SharingProblem.unavailable =>
          "Sharing the screen didn't work on this phone.",
        SharingProblem.screenshot =>
          "I can't see your screen any more, because Android ended the sharing "
              'for your screenshot.',
      },
    ),
  );

  void _onChatEvent(LiveChatEvent event) {
    switch (event) {
      case NewsArrived(:final news):
        _delivery.add(news);
      case NewsWithdrawn(:final newsId):
        _delivery.withdraw(newsId);
        _screen?.catchUp();
      case ProgressNoted(:final text):
        _delivery.note(text);
      case RequestFinished(:final requestId):
        _call.requestFinished(requestId);
        _stopLooking(requestId);
      case ApprovalChanged(:final approval):
        _approval = approval;
        _onChanged();
      case StopAsked():
        _onStopAsked();
      case ScreenNeeded(:final question):
        _onScreenNeeded(question);
      case ScreenLeft():
        stopSharingScreen();
      case PhoneTaskChanged(:final task):
        _phoneTask = task;
        _onChanged();
    }
  }

  /// Rather ends the call than listens on when the user believes it doesn't.
  Future<void> _changeSound(Future<void> Function() change) async {
    try {
      await change();
    } on Exception {
      hangUp();
    }
  }

  Future<void> _attempt(Future<void> Function() action) async {
    try {
      await action();
    } on Exception {
      return;
    }
  }

  Future<void> _inTime(Future<void> Function() step) async {
    final late = Completer<void>();
    final timer = _startTimer(longestEndingStep, late.complete);
    await Future.any([_attempt(step), late.future]);
    timer.cancel();
  }
}
