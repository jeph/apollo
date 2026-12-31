import 'dart:async';

import 'package:apollo/android_control/domain/device_bridge.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/news_delivery.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// A step of hanging up takes a second, or six when the call was still
/// starting. The bubble must not stay on the screen for one that never ends.
const longestEndingStep = Duration(seconds: 8);

/// One Live call with everything around it: the microphone, the chat Hermes
/// answers in, and what the voice tells from there.
final class LiveSession({
  required final LiveMicrophone _microphone,
  required final LiveChat _chat,
  required final VoiceCall _voice,
  required TellingJudge judge,
  required final DeviceAccess Function() _deviceAccess,
  required final Timer Function(Duration, void Function()) _startTimer,
  required final void Function() _onChanged,

  /// Gets the ID of the message in the chat.
  required final void Function(String messageId) _onRequestSent,
  required final void Function() _onStopAsked,

  /// Gets what was said that the chat doesn't show, or not yet.
  required final void Function(List<SpokenLine> lines) _onTalk,
  required Duration? quietTime,
  required final bool _listensThroughout,
}) {
  this {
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
    _reported = _delivery.reports.forEach(_chat.report);
  }

  late final LiveCall _call;
  late final NewsDelivery _delivery;
  late final Future<void> _reported;
  StreamSubscription<LiveMicrophoneEvent>? _held;
  final _ended = Completer<CallEnd>();
  LiveApproval? _approval;
  DeviceTask? _deviceTask;

  String get conversationId => _chat.conversationId;

  LiveState get state => _call.state;

  LiveApproval? get approval => state is LiveOngoing ? _approval : null;

  DeviceTask? get deviceTask => _deviceTask;

  /// How loud the user is, from 0 to 1.
  Stream<double> get microphoneLevel => _voice.microphoneLevel;

  /// How loud the voice is, from 0 to 1.
  Stream<double> get voiceLevel => _voice.voiceLevel;

  /// Completes once the call is over and the microphone is free, whatever went
  /// wrong on the way.
  Future<CallEnd> run() async {
    final events = _chat.events.listen(_onChatEvent);
    if (state is! LiveEnded) {
      _held = _microphone
          .hold(listensThroughout: _listensThroughout)
          .listen(_onMicrophoneEvent);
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

  /// The user is busy with the chat, so the call isn't quiet.
  void noteActivity() => _call.noteActivity();

  void answerApproval(String promptId, String choice) {
    if (state is LiveOngoing) unawaited(_chat.answerApproval(promptId, choice));
  }

  void _onState(LiveState state) {
    if (state case LiveEnded(:final reason)) _ended.complete(reason);
    _onChanged();
  }

  void _onMicrophoneEvent(LiveMicrophoneEvent event) {
    switch (event) {
      case LiveMicrophoneOpening():
        _call.start(isMicrophoneOpen: false);
      case LiveMicrophoneStarted():
        _call.start();
        unawaited(_changeSound(_call.microphoneOpened));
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
    _chat.hear(event, isTellingNews: _delivery.isTelling);
    if (event case RequestHandedOver(:final id, :final text)) {
      unawaited(_handOver(id, text));
    }
  }

  Future<void> _handOver(String requestId, String text) async {
    final String? messageId;
    try {
      messageId = await _chat.handOver(
        requestId: requestId,
        text: text,
        access: _deviceAccess(),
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
      return;
    }
    if (messageId != null) _onRequestSent(messageId);
  }

  void _onChatEvent(LiveChatEvent event) {
    switch (event) {
      case NewsArrived(:final news):
        _delivery.add(news);
      case NewsWithdrawn(:final newsId):
        _delivery.withdraw(newsId);
      case ProgressNoted(:final text):
        _delivery.note(text);
      case RequestTyped(:final messageId, :final text):
        _call.requestStarted(messageId);
        noteActivity();
        unawaited(_attempt(() => _voice.noteTyped(text)));
      case TalkChanged(:final lines):
        _onTalk(lines);
      case RequestFinished(:final requestId):
        _call.requestFinished(requestId);
      case ApprovalChanged(:final approval):
        _approval = approval;
        _onChanged();
      case StopAsked():
        _onStopAsked();
      case DeviceTaskChanged(:final task):
        _deviceTask = task;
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
