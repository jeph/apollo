import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/live_introduction.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';
import 'package:flutter/foundation.dart';

/// Usually Android opens it within half a second, or refuses at once.
const longestSheetOpening = Duration(seconds: 3);

/// Usually Apollo is connected when the card opens, or a second later.
const longestConnecting = Duration(seconds: 10);

/// Speech is rarely louder than this, and hardly heard below [_quietDecibels].
const _loudDecibels = -10.0;

/// The bubble never moves fully for a voice that has only been fainter.
const _faintVoice = 0.1;
const _quietDecibels = -45.0;

/// Joins a Live call to the assistant's bubble and sheet. The card is for text
/// and Live is only the bubble, so opening the sheet ends the call.
final class AssistantLive extends ChangeNotifier {
  new({
    required this._platform,
    required this._microphone,
    required this._openChat,
    required this._createVoice,
    required this._judge,
    required this._service,
    required this._introduction,
    required this._settings,
    required this._screen,
    required this._startTimer,
    required this._now,
    required this._agentName,
  }) {
    _connections = _service.watchConnectionSnapshot().listen(_followConnection);
  }

  final AssistantPlatform _platform;
  final LiveMicrophone _microphone;

  /// Goes on in the given chat, or in a new one.
  final Future<LiveChat> Function(String? conversationId) _openChat;
  final VoiceCall Function() _createVoice;
  final TellingJudge _judge;
  final ChatService _service;
  final LiveIntroductionRepository _introduction;
  final LiveSettings _settings;
  final LiveScreen _screen;
  final Timer Function(Duration, void Function()) _startTimer;
  final DateTime Function() _now;
  final String Function() _agentName;

  final _messageIds = <String>{};
  LiveSession? _session;
  bool _isTelling = false;
  double _microphoneLevel = 0;
  double _voiceLevel = 0;
  double _loudestVoice = _faintVoice;
  double _shownLoudness = 0;
  bool _isOn = false;
  bool _isHungUp = false;

  /// What the user chose while the chat was still opening.
  bool _startsMuted = false;
  bool _isSheetOpen = false;

  /// Apollo itself is open, which can say why no call starts as the card does.
  bool _isInApp = false;
  bool _hasClosedSheet = false;
  bool _isDisposed = false;

  /// While the sheet is on its way to show the chat of the call.
  Completer<void>? _openingSheet;
  LiveNotice? _notice;
  bool _isPreparing = false;
  bool _isIntroducing = false;

  /// Ends the wait for the connection.
  Completer<void>? _connecting;
  DateTime? _allowanceBackAt;
  late final StreamSubscription<ChatConnectionSnapshot> _connections;

  /// Whether the power button starts a call.
  bool get startsWithGesture => _settings.preferences.opensInLive;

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

  /// The chat whose news the voice is telling. Nobody hears it on hold.
  String? get tellingConversationId => switch (_session?.state) {
    LiveOngoing(isOnHold: true) => null,
    _ => _isTelling ? conversationId : null,
  };

  LiveApproval? get approval => _session?.approval;

  /// Null while there is no call yet that could share the screen.
  ScreenSharing? get sharing => isReady ? _session?.sharing : null;

  /// Why the last call ended, until the user has seen it.
  LiveNotice? get notice => _notice;

  LiveNotice? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  /// The card explains Live and waits for [acceptIntroduction] or
  /// [declineIntroduction].
  bool get isIntroducing => _isIntroducing;

  bool get isPreparing => _isPreparing;

  /// Whether a call would fail as things are.
  bool get isBlocked =>
      _service.connectionSnapshot.hasFailed ||
      (_allowanceBackAt?.isAfter(_now()) ?? false);

  /// The sheet is opening for the chat of the call, whatever else has news.
  bool get opensChat => _openingSheet != null;

  /// A request from the call only counts while the call says so. [typed] is the
  /// question from the sheet that Hermes works on.
  PhoneTask? phoneTaskBesides(PhoneTask? typed) {
    if (!_isOn) return typed;
    return _session?.phoneTask ??
        (_messageIds.contains(typed?.id) ? null : typed);
  }

  /// Whether a call goes ahead, which then waits for the connection by itself.
  /// If not, the open card or Apollo says why or asks for what is missing.
  /// Without either nothing happens. [allowsBubble] first leads to Android's
  /// setting for it.
  ///
  /// [onRequestSent] gets the IDs of the chat and of the message in it, and
  /// [onStopAsked] those of everything that was sent in the call.
  Future<bool> start({
    required String? Function() conversationId,
    required PhoneAccess Function() phoneAccess,
    required void Function(String conversationId, String messageId)
    onRequestSent,
    required void Function(String conversationId, Set<String> messageIds)
    onStopAsked,
    bool allowsBubble = false,
  }) async {
    if (_isOn || _isPreparing || _isIntroducing) return false;
    _isPreparing = true;
    _isHungUp = false;
    _notice = null;
    try {
      if (!await _prepare(allowsBubble: allowsBubble) || _isHungUp) {
        return false;
      }
    } finally {
      _isPreparing = false;
      _changed();
    }
    unawaited(
      _call(
        conversationId(),
        phoneAccess: phoneAccess,
        onRequestSent: onRequestSent,
        onStopAsked: onStopAsked,
      ),
    );
    return true;
  }

  Future<void> acceptIntroduction() async {
    _isIntroducing = false;
    await _introduction.accept();
  }

  void declineIntroduction() {
    _isIntroducing = false;
    _changed();
  }

  void dismissNotice() => _notice = null;

  Future<bool> _prepare({required bool allowsBubble}) async {
    if (!await _introduction.wasAccepted()) {
      _isIntroducing = _canAsk;
      return false;
    }
    try {
      final showsBubble = allowsBubble
          ? await _platform.requestBubble()
          : await _platform.canShowBubble();
      if (!showsBubble) {
        _show(bubbleBlockedNotice(_agentName()));
        return false;
      }
      if ((await _platform.state()).microphone) return true;
      if (!_canAsk) return false;
      switch (await _platform.requestMicrophone()) {
        case MicrophonePermission.granted:
          return true;
        case MicrophonePermission.denied:
          _show(
            _noticeOf(
              const MicrophoneRefused(LiveMicrophoneRefusal.permission),
            ),
          );
        case MicrophonePermission.blocked:
          _show(microphoneBlockedNotice);
      }
    } on AssistantFailure {
      _show(
        _noticeOf(const MicrophoneRefused(LiveMicrophoneRefusal.unavailable)),
      );
    }
    return false;
  }

  bool get _canAsk => _isSheetOpen || _isInApp;

  void _show(LiveNotice? notice) {
    if (_canAsk) _notice = notice;
  }

  LiveNotice? _noticeOf(CallEnd end) => liveNotice(
    end,
    connection: _service.connectionSnapshot,
    isUnpaired: _service.refusedDeviceId != null,
    now: _now(),
    agentName: _agentName(),
  );

  Future<void> _call(
    String? conversationId, {
    required PhoneAccess Function() phoneAccess,
    required void Function(String conversationId, String messageId)
    onRequestSent,
    required void Function(String conversationId, Set<String> messageIds)
    onStopAsked,
  }) async {
    _isOn = true;
    _startsMuted = false;
    _hasClosedSheet = false;
    _messageIds.clear();
    _changed();
    try {
      final end = await _run(
        conversationId,
        phoneAccess: phoneAccess,
        onRequestSent: onRequestSent,
        onStopAsked: onStopAsked,
      );
      _allowanceBackAt = end is UsedUp ? end.resetsAt : null;
      _notice = _noticeOf(end);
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
    _stopConnecting();
    _session?.hangUp();
  }

  void receive(AssistantEvent event) {
    switch (event) {
      case AssistantOpened():
        _isSheetOpen = true;
        _isInApp = false;
        _sheetArrived();
        if (_isOn) hangUp();
      case AssistantClosed():
        // Nothing listens yet, so whoever closes the card has given up.
        if (_isPreparing || _connecting != null) hangUp();
        _isSheetOpen = false;
        _isIntroducing = false;
        _notice = null;
      case AssistantRequestedInApp():
        _isInApp = true;
        _sheetArrived();
      case AssistantDismissed():
        hangUp();
      case BubbleTouched(gesture: BubbleGesture.toggleMute):
        _toggleMute();
      case BubbleTouched(gesture: BubbleGesture.openChat):
        if (!_isOn) return;
        _openSheet();
        hangUp();
      case BubbleTouched(gesture: BubbleGesture.hangUp || BubbleGesture.drop):
        hangUp();
      case BubbleTouched(gesture: BubbleGesture.shareScreen):
        _session?.shareScreen();
      case BubbleTouched(gesture: BubbleGesture.stopSharing):
        _session?.stopSharingScreen();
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
    if (!await _connect()) {
      return _isHungUp ? const HungUp() : const CallUnavailable();
    }
    final LiveChat chat;
    try {
      chat = await _openChat(conversationId);
    } on Exception {
      return const CallUnavailable();
    }
    final session = LiveSession(
      microphone: _microphone,
      chat: chat,
      voice: _createVoice(),
      judge: _judge,
      phoneAccess: phoneAccess,
      quietTime: _settings.quietTime,
      screen: _screen,
      startTimer: _startTimer,
      onChanged: _followSession,
      onRequestSent: (messageId) {
        _messageIds.add(messageId);
        onRequestSent(chat.conversationId, messageId);
      },
      onStopAsked: () => onStopAsked(chat.conversationId, _messageIds),
    );
    _session = session;
    _isTelling = true;
    _changed();
    if (_startsMuted) session.toggleMute();
    if (_isHungUp) session.hangUp();
    _microphoneLevel = _voiceLevel = 0;
    _loudestVoice = _faintVoice;
    final microphoneLevels = session.microphoneLevel.listen((level) {
      _microphoneLevel = level;
      _showLoudness();
    });
    final voiceLevels = session.voiceLevel.listen((level) {
      _voiceLevel = level;
      _loudestVoice = math.max(_loudestVoice, level);
      _showLoudness();
    });
    try {
      return await session.run();
    } finally {
      _isTelling = false;
      _changed();
      unawaited(microphoneLevels.cancel());
      unawaited(voiceLevels.cancel());
    }
  }

  void _showLoudness() {
    final isTalking = look?.look == LiveLook.talking;
    final loudness = isTalking
        ? _voiceLevel / _loudestVoice
        : _loudness(_microphoneLevel);
    if (loudness == _shownLoudness) return;
    _shownLoudness = loudness;
    unawaited(_request(() => _platform.showLoudness(loudness)));
  }

  Future<bool> _connect() async {
    if (_service.connectionSnapshot.isConnected) return true;
    final connecting = _connecting = Completer<void>();
    final timer = _startTimer(longestConnecting, _stopConnecting);
    unawaited(
      _service.reconnectNow().whenComplete(
        () => _followConnection(_service.connectionSnapshot),
      ),
    );
    await connecting.future;
    _connecting = null;
    timer.cancel();
    return !_isHungUp && _service.connectionSnapshot.isConnected;
  }

  void _followConnection(ChatConnectionSnapshot connection) {
    final isTrying = connection.state == ChatGatewayConnectionState.connecting;
    if (connection.isConnected || (connection.hasFailed && !isTrying)) {
      _stopConnecting();
    }
  }

  void _stopConnecting() {
    final connecting = _connecting;
    if (connecting != null && !connecting.isCompleted) connecting.complete();
  }

  void _followSession() {
    if (isReady && _isSheetOpen && !_hasClosedSheet) {
      _hasClosedSheet = true;
      unawaited(_request(_platform.close));
    }
    _showLoudness();
    _changed();
  }

  bool get isReady => _session?.state is LiveOngoing && !isStarting;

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
    unawaited(_connections.cancel());
    hangUp();
    super.dispose();
  }
}

double _loudness(double peak) {
  final decibels = 20 * math.log(peak) / math.ln10;
  return ((decibels - _quietDecibels) / (_loudDecibels - _quietDecibels)).clamp(
    0,
    1,
  );
}
