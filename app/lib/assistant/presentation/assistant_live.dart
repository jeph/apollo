import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';
import 'package:flutter/foundation.dart';

/// Usually Android opens it within half a second, or refuses at once.
const longestSheetOpening = Duration(seconds: 3);

/// Speech is rarely louder than this, and hardly heard below [_quietDecibels].
const _loudDecibels = -10.0;
const _quietDecibels = -45.0;

/// Joins a Live call to the assistant's bubble and sheet. The card is for text
/// and Live is only the bubble, so opening the sheet ends the call.
final class AssistantLive extends ChangeNotifier {
  new({
    required this._platform,
    required this._microphone,
    required this._openChat,
    required this._createVoice,
    required this._isConnected,
    required this._startTimer,
    required this._now,
  });

  final AssistantPlatform _platform;
  final LiveMicrophone _microphone;

  /// Goes on in the given chat, or in a new one.
  final Future<LiveChat> Function(String? conversationId) _openChat;
  final VoiceCall Function(String conversationId) _createVoice;
  final bool Function() _isConnected;
  final Timer Function(Duration, void Function()) _startTimer;
  final DateTime Function() _now;

  final _messageIds = <String>{};
  LiveSession? _session;
  bool _isOn = false;
  bool _isHungUp = false;

  /// What the user chose while the chat was still opening.
  bool _startsMuted = false;
  bool _isSheetOpen = false;
  bool _hasClosedSheet = false;
  bool _isDisposed = false;

  /// While the sheet is on its way to show the chat of the call.
  Completer<void>? _openingSheet;
  String? _notice;

  /// From the first tap until the microphone is free again.
  bool get isOn => _isOn;

  bool get isStarting => switch (_session?.state) {
    LiveIdle() || LiveOngoing(phase: LivePhase.starting) => true,
    LiveOngoing() || LiveEnded() => false,
    null => _isOn,
  };

  BubbleLook? get look => _isOn
      ? (_session?.state ?? LiveIdle(isMuted: _startsMuted)).bubble
      : null;

  String? get conversationId => _session?.conversationId;

  LiveApproval? get approval => _session?.approval;

  /// Why the last call ended, until the user has seen it.
  String? get notice => _notice;

  String? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  /// The sheet is opening for the chat of the call, whatever else has news.
  bool get opensChat => _openingSheet != null;

  /// A request from the call only counts while the call says so. [typed] is the
  /// question from the sheet that Hermes works on.
  PhoneTask? phoneTaskBesides(PhoneTask? typed) {
    if (!_isOn) return typed;
    return _session?.phoneTask ??
        (_messageIds.contains(typed?.id) ? null : typed);
  }

  /// [onRequestSent] gets the IDs of the chat and of the message in it, and
  /// [onStopAsked] those of everything that was sent in the call.
  Future<void> start({
    required String? conversationId,
    required PhoneAccess Function() phoneAccess,
    required void Function(String conversationId, String messageId)
    onRequestSent,
    required void Function(String conversationId, Set<String> messageIds)
    onStopAsked,
  }) async {
    if (_isOn) return;
    _isOn = true;
    _isHungUp = false;
    _startsMuted = false;
    _hasClosedSheet = false;
    _notice = null;
    _messageIds.clear();
    _changed();
    try {
      final end = await _run(
        conversationId,
        phoneAccess: phoneAccess,
        onRequestSent: onRequestSent,
        onStopAsked: onStopAsked,
      );
      _notice = liveNotice(end, isConnected: _isConnected(), now: _now());
      if (_notice != null) _openSheet();
      await _openingSheet?.future;
    } finally {
      _openingSheet = null;
      _isOn = false;
      _session = null;
      _changed();
    }
  }

  void hangUp() {
    _isHungUp = true;
    _session?.hangUp();
  }

  void receive(AssistantEvent event) {
    switch (event) {
      case AssistantOpened():
        _isSheetOpen = true;
        _sheetArrived();
        if (_isOn) hangUp();
      case AssistantClosed():
        _isSheetOpen = false;
        _notice = null;
      case AssistantRequestedInApp():
        _sheetArrived();
      case AssistantDismissed():
        hangUp();
      case BubbleTouched(gesture: BubbleGesture.tap):
        _toggleMute();
      case BubbleTouched(gesture: BubbleGesture.doubleTap):
        if (!_isOn) return;
        _openSheet();
        hangUp();
      case BubbleTouched(gesture: BubbleGesture.drop):
        hangUp();
      case ApprovalAnswered(:final promptId, :final choice):
        _session?.answerApproval(promptId, choice);
    }
  }

  void _toggleMute() {
    if (_session case final session?) return session.toggleMute();
    if (!_isOn) return;
    _startsMuted = !_startsMuted;
    _changed();
  }

  Future<CallEnd> _run(
    String? conversationId, {
    required PhoneAccess Function() phoneAccess,
    required void Function(String conversationId, String messageId)
    onRequestSent,
    required void Function(String conversationId, Set<String> messageIds)
    onStopAsked,
  }) async {
    final LiveChat chat;
    try {
      chat = await _openChat(conversationId);
    } on Exception {
      return const CallUnavailable();
    }
    final session = LiveSession(
      microphone: _microphone,
      chat: chat,
      voice: _createVoice(chat.conversationId),
      phoneAccess: phoneAccess,
      startTimer: _startTimer,
      onChanged: _followSession,
      onRequestSent: (messageId) {
        _messageIds.add(messageId);
        onRequestSent(chat.conversationId, messageId);
      },
      onStopAsked: () => onStopAsked(chat.conversationId, _messageIds),
    );
    _session = session;
    if (_startsMuted) session.toggleMute();
    if (_isHungUp) session.hangUp();
    final levels = session.microphoneLevel
        .map(_loudness)
        .distinct()
        .listen(
          (loudness) =>
              unawaited(_request(() => _platform.showLoudness(loudness))),
        );
    try {
      return await session.run();
    } finally {
      unawaited(levels.cancel());
    }
  }

  void _followSession() {
    final isReady = _session?.state is LiveOngoing && !isStarting;
    if (isReady && _isSheetOpen && !_hasClosedSheet) {
      _hasClosedSheet = true;
      unawaited(_request(_platform.close));
    }
    _changed();
  }

  void _openSheet() {
    if (_isSheetOpen || _openingSheet != null) return;
    final opening = _openingSheet = Completer<void>();
    final timer = _startTimer(longestSheetOpening, _sheetArrived);
    unawaited(opening.future.whenComplete(timer.cancel));
    unawaited(_request(_platform.openSheet, onFailure: _sheetArrived));
  }

  void _sheetArrived() {
    final opening = _openingSheet;
    if (opening != null && !opening.isCompleted) opening.complete();
  }

  Future<void> _request(
    Future<void> Function() action, {
    void Function()? onFailure,
  }) async {
    try {
      await action();
    } on AssistantFailure {
      onFailure?.call();
    }
  }

  void _changed() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    hangUp();
    super.dispose();
  }
}

double _loudness(double peak) {
  if (peak <= 0) return 0;
  final decibels = 20 * math.log(peak) / math.ln10;
  return ((decibels - _quietDecibels) / (_loudDecibels - _quietDecibels)).clamp(
    0,
    1,
  );
}
