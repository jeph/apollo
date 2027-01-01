import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/live_introduction.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/device_task.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/headset_button.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:flutter/foundation.dart';

/// Usually it opens within half a second, or the system refuses at once.
const longestSheetOpening = Duration(seconds: 3);

/// Usually Apollo is connected when the card opens, or a second later.
const longestConnecting = Duration(seconds: 10);

/// Speech is rarely louder than this, and hardly heard below [_quietDecibels].
const _loudDecibels = -10.0;

/// The bubble never moves fully for a voice that has only been fainter.
const _faintVoice = 0.1;
const _quietDecibels = -45.0;

typedef LiveCallbacks = ({
  DeviceAccess Function() deviceAccess,

  /// Gets the IDs of the chat and of the message in it.
  void Function(String conversationId, String messageId) onRequestSent,

  /// Gets the IDs of the chat and of everything that was said in the call.
  void Function(String conversationId, Set<String> messageIds) onStopAsked,

  /// Gets the ID of the chat, after a call in which Hermes was asked nothing.
  void Function(String conversationId) onSavedAlone,
});

/// What is said in the chat of a call and not shown there otherwise. A record
/// with other `hasLines` follows when the first line comes or the last goes.
/// Once it `isSaved`, only a page that doesn't know the chat yet needs it.
typedef LiveTalk = ({
  String conversationId,
  bool hasLines,
  bool isSaved,
  ValueListenable<List<SpokenLine>> lines,
});

/// Joins a Live call to the assistant's bubble and sheet. Opening the sheet
/// ends the call, unless the user has turned its chat on.
final class AssistantLive({
  required final AssistantPlatform _platform,
  required final LiveMicrophone _microphone,

  /// Null where no button of a headset can start a call.
  required final HeadsetButton? _headset,

  /// Goes on in the given chat, or in a new one.
  required final Future<LiveChat> Function(
    CallKind kind,
    String? conversationId,
  )
  _openChat,
  required final VoiceCall Function(CallKind kind, String conversationId)
  _createVoice,
  required final TellingJudge _judge,
  required final ChatService _service,
  required final LiveIntroductionRepository _introduction,
  required final LiveSettings _settings,
  required final Timer Function(Duration, void Function()) _startTimer,
  required final DateTime Function() _now,
  required final String Function() _agentName,
}) extends ChangeNotifier {
  this {
    _connections = _service.watchConnectionSnapshot().listen(_followConnection);
  }

  final _messageIds = <String>{};
  final _talk = ValueNotifier<List<SpokenLine>>(const []);
  final _liveTalk = ValueNotifier<LiveTalk?>(null);
  LiveChat? _talkingChat;
  bool _isTalkSaved = false;
  LiveChat? _savingChat;
  LiveSession? _session;
  bool _isTelling = false;
  double _microphoneLevel = 0;
  double _voiceLevel = 0;
  double _loudestVoice = _faintVoice;
  CallLoudness _shownLoudness = (user: 0, voice: 0);
  CallKind _kind = CallKind.live;
  bool _isOn = false;
  bool _isHungUp = false;

  /// The headset's button started the call, and nobody may look at the screen.
  bool _isFromHeadset = false;
  bool _saidListening = false;
  bool _isDismissed = false;

  /// What the user chose while the chat was still opening.
  bool _startsMuted = false;
  bool _isChatOn = false;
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
  final _allowancesBackAt = <CallKind, DateTime>{};
  late final StreamSubscription<ChatConnectionSnapshot> _connections;

  /// Whether the assistant gesture starts a call.
  bool get startsWithGesture => _settings.preferences.opensInLive;

  /// From the first tap until the microphone is free again.
  bool get isOn => _isOn;

  /// Of the call that is on, or else of the last one that was asked for.
  CallKind get kind => _kind;

  /// Whether the device belongs to Skydive, so that Hermes must not use it.
  bool get isPilotOn => _isOn && _kind == CallKind.pilot;

  bool get isStarting => switch (_session?.state) {
    LiveIdle() || LiveOngoing(phase: LivePhase.starting) => true,
    LiveOngoing() || LiveEnded() => false,
    null => _isOn,
  };

  /// Whether the sheet goes along with the call, so that the user can type.
  bool get isChatOn => _isOn && _isChatOn;

  /// What was said that its chat doesn't show, or not yet.
  ValueListenable<List<SpokenLine>> get talk => _talk;

  /// Stays after a call in which something was said, until the next one.
  ValueListenable<LiveTalk?> get liveTalk => _liveTalk;

  /// Answer a press with [startFromHeadset] or [refuseHeadset], and a release
  /// with [releaseHeadset].
  Stream<HeadsetEvent> get headsetEvents =>
      _headset?.events ?? const Stream.empty();

  BubbleLook? get look => _isOn
      ? (_session?.state ?? LiveIdle(isMuted: _startsMuted)).bubble
      : null;

  /// The last call may still become a chat of its own.
  bool get isSaving => _savingChat != null;

  String? get conversationId => _session?.conversationId;

  /// The chat whose news the voice is telling. Nobody hears it on hold.
  String? get tellingConversationId => switch (_session?.state) {
    LiveOngoing(isOnHold: true) => null,
    _ => _isTelling ? conversationId : null,
  };

  LiveApproval? get approval => _session?.approval;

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
  bool isBlocked(CallKind kind) =>
      _service.connectionSnapshot.hasFailed ||
      (_allowancesBackAt[kind]?.isAfter(_now()) ?? false);

  /// The sheet is opening for the chat of the call, whatever else has news.
  bool get opensChat => _openingSheet != null;

  /// A request from the call only counts while the call says so. [typed] is the
  /// question from the sheet that Hermes works on.
  DeviceTask? deviceTaskBesides(DeviceTask? typed) {
    if (!_isOn) return typed;
    if (isPilotOn) return null;
    return _session?.deviceTask ??
        (_messageIds.contains(typed?.id) ? null : typed);
  }

  /// Whether a call goes ahead, which then waits for the connection by itself.
  /// If not, the open card or Apollo says why or asks for what is missing.
  /// Without either nothing happens. [allowsBubble] first leads to the system's
  /// setting for it.
  Future<bool> start(
    CallKind kind, {
    required String? Function() conversationId,
    required LiveCallbacks callbacks,
    bool allowsBubble = false,
  }) async {
    if (_isOn || _isPreparing || _isIntroducing) return false;
    _isFromHeadset = false;
    _kind = kind;
    return await _start(conversationId, callbacks, allowsBubble: allowsBubble);
  }

  /// Starts a call in a new chat, or plays that it can't. Nobody looks at the
  /// screen, so it asks for nothing.
  Future<void> startFromHeadset(LiveCallbacks callbacks) async {
    if (_isOn || _isPreparing || _isIntroducing) return refuseHeadset();
    _isFromHeadset = true;
    _saidListening = false;
    _kind = CallKind.live;
    final starts = await _start(() => null, callbacks, allowsBubble: false);
    if (!starts) refuseHeadset();
  }

  void refuseHeadset() => _closeHeadset(hasFailed: true);

  void releaseHeadset() {
    if (_isFromHeadset) hangUp();
  }

  void _closeHeadset({required bool hasFailed}) =>
      unawaited(_tellHeadset((headset) => headset.close(hasFailed: hasFailed)));

  Future<void> _tellHeadset(
    Future<void> Function(HeadsetButton headset) action,
  ) async {
    final headset = _headset;
    if (headset == null) return;
    try {
      await action(headset);
    } on HeadsetFailure {
      return;
    }
  }

  Future<bool> _start(
    String? Function() conversationId,
    LiveCallbacks callbacks, {
    required bool allowsBubble,
  }) async {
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
    unawaited(_call(conversationId(), callbacks));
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
        _show(bubbleBlockedNotice(_kind, _platform.system, _agentName()));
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
          _show(microphoneBlockedNotice(_platform.system));
      }
    } on AssistantFailure {
      _show(
        _noticeOf(const MicrophoneRefused(LiveMicrophoneRefusal.unavailable)),
      );
    }
    return false;
  }

  bool get _canAsk => !_isFromHeadset && (_isSheetOpen || _isInApp);

  void _show(LiveNotice? notice) {
    if (_canAsk) _notice = notice;
  }

  LiveNotice? _noticeOf(CallEnd end) => liveNotice(
    end,
    kind: _kind,
    system: _platform.system,
    connection: _service.connectionSnapshot,
    isUnpaired: _service.refusedDeviceId != null,
    now: _now(),
    agentName: _agentName(),
  );

  Future<void> _call(String? conversationId, LiveCallbacks callbacks) async {
    _isOn = true;
    _isChatOn = false;
    _isDismissed = false;
    _startsMuted = false;
    _hasClosedSheet = false;
    _messageIds.clear();
    _changed();
    var hasFailed = true;
    try {
      final end = await _run(conversationId, callbacks);
      hasFailed = end is! HungUp && end is! WentQuiet;
      if (end is UsedUp) {
        _allowancesBackAt[_kind] = end.resetsAt;
      } else {
        _allowancesBackAt.remove(_kind);
      }
      final notice = _noticeOf(end);
      if (_isFromHeadset) {
        // Doesn't open the card, but is there when the user does.
        _notice = hasFailed ? notice : null;
      } else if (end is WentQuiet && !_isSheetOpen) {
        unawaited(_request(() => _platform.showMessage(notice!.title)));
      } else {
        _notice = notice;
        if (notice != null) _openSheet();
      }
      await _openingSheet?.future;
    } finally {
      if (_isFromHeadset) _closeHeadset(hasFailed: hasFailed);
      _isOn = false;
      _session = null;
      _changed();
    }
  }

  /// The user is busy with the chat, so the call isn't quiet.
  void noteActivity() => _session?.noteActivity();

  void hangUp() {
    _isHungUp = true;
    _stopConnecting();
    _session?.hangUp();
  }

  void receive(AssistantEvent event) {
    switch (event) {
      case AssistantOpened(:final resume):
        _isSheetOpen = true;
        _isInApp = false;
        _sheetArrived();
        if (resume && _isChatOn) {
          noteActivity();
        } else if (_isOn) {
          hangUp();
        }
      case AssistantLeaving():
        break;
      case AssistantClosed():
        // Nothing listens yet, so whoever closes the card has given up.
        if (_isPreparing || _connecting != null) hangUp();
        _isSheetOpen = false;
        noteActivity();
        _isIntroducing = false;
        _notice = null;
      case AssistantRequestedInApp():
        _isInApp = true;
        _sheetArrived();
        leaveChat();
      case AssistantDismissed():
        _isDismissed = true;
        hangUp();
      case BubbleTouched(gesture: BubbleGesture.toggleMute):
        toggleMute();
      case BubbleTouched(gesture: BubbleGesture.openChat):
        if (_isOn) _turnChatOn();
      case BubbleTouched(gesture: BubbleGesture.toggleChat):
        toggleChat();
      case BubbleTouched(gesture: BubbleGesture.hangUp || BubbleGesture.drop):
        hangUp();
      case ApprovalAnswered(:final promptId, :final choice):
        _session?.answerApproval(promptId, choice);
    }
  }

  void toggleChat() {
    if (!_isOn) return;
    if (!_isChatOn) return _turnChatOn();
    _isChatOn = false;
    if (_isSheetOpen) unawaited(_request(_platform.close));
    _changed();
  }

  /// Apollo shows the chat instead of the sheet.
  void leaveChat() {
    if (!_isChatOn) return;
    _isChatOn = false;
    _changed();
  }

  void _turnChatOn() {
    _isChatOn = _hasClosedSheet = true;
    _openSheet();
    _changed();
  }

  void toggleMute() {
    if (_session case final session?) return session.toggleMute();
    if (!_isOn) return;
    _startsMuted = !_startsMuted;
    _changed();
  }

  Future<CallEnd> _run(String? conversationId, LiveCallbacks callbacks) async {
    if (!await _connect()) {
      return _isHungUp ? const HungUp() : const CallUnavailable();
    }
    final LiveChat chat;
    try {
      chat = await _openChat(_kind, conversationId);
    } on Exception {
      return const CallUnavailable();
    }
    final session = LiveSession(
      microphone: _microphone,
      chat: chat,
      voice: _createVoice(_kind, chat.conversationId),
      judge: _judge,
      deviceAccess: callbacks.deviceAccess,
      quietTime: _settings.preferences.quietTime,
      listensThroughout: _kind.listensThroughout,
      startTimer: _startTimer,
      onChanged: _followSession,
      onRequestSent: (messageId) {
        _messageIds.add(messageId);
        callbacks.onRequestSent(chat.conversationId, messageId);
      },
      onStopAsked: () =>
          callbacks.onStopAsked(chat.conversationId, _messageIds),
      onTalk: _followTalk,
    );
    _session = session;
    _isTelling = true;
    _talkIn(chat);
    _changed();
    if (_startsMuted) session.toggleMute();
    if (_isHungUp) session.hangUp();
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
      final end = await session.run();
      if (!_isDismissed) _savingChat = chat;
      unawaited(
        _followSaving(chat, _isDismissed ? null : callbacks.onSavedAlone),
      );
      return end;
    } finally {
      _isTelling = false;
      _changed();
      unawaited(microphoneLevels.cancel());
      unawaited(voiceLevels.cancel());
      _microphoneLevel = _voiceLevel = 0;
      _showLoudness();
    }
  }

  Future<void> _followSaving(
    LiveChat chat,
    void Function(String conversationId)? onSavedAlone,
  ) async {
    final isSavedAlone = await chat.isSavedAlone;
    if (_isDisposed) return;
    if (isSavedAlone) onSavedAlone?.call(chat.conversationId);
    if (_savingChat == chat) {
      _savingChat = null;
      _changed();
    }
    if (_talkingChat != chat) return;
    if (_talk.value.isEmpty) return _talkIn(null);
    _isTalkSaved = true;
    _showTalk();
  }

  void _talkIn(LiveChat? chat) {
    _talkingChat = chat;
    _isTalkSaved = false;
    _followTalk(const []);
    _showTalk();
  }

  void _showTalk() {
    if (_isDisposed) return;
    final id = _talkingChat?.conversationId;
    _liveTalk.value = id == null
        ? null
        : (
            conversationId: id,
            hasLines: _talk.value.isNotEmpty,
            isSaved: _isTalkSaved,
            lines: _talk,
          );
  }

  void _followTalk(List<SpokenLine> lines) {
    if (_isDisposed) return;
    final appears = lines.isEmpty != _talk.value.isEmpty;
    _talk.value = lines;
    if (!appears) return;
    _showTalk();
    _changed();
  }

  void _showLoudness() {
    final loudness = (
      user: _loudness(_microphoneLevel),
      voice: _voiceLevel / _loudestVoice,
    );
    if (loudness == _shownLoudness) return;
    _shownLoudness = loudness;
    unawaited(_request(() => _platform.showLoudness(loudness)));
  }

  Future<bool> _connect() async {
    if (_service.isConnected) return true;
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
    return !_isHungUp && _service.isConnected;
  }

  void _followConnection(ChatConnectionSnapshot connection) {
    final isTrying = connection.state == ChatGatewayConnectionState.connecting;
    if (_service.isConnected || (connection.hasFailed && !isTrying)) {
      _stopConnecting();
    }
  }

  void _stopConnecting() {
    final connecting = _connecting;
    if (connecting != null && !connecting.isCompleted) connecting.complete();
  }

  void _followSession() {
    if (_isSheetOpen && isReady && !_hasClosedSheet) {
      _hasClosedSheet = true;
      unawaited(_request(_platform.close));
    }
    if (isReady && _isFromHeadset && !_saidListening) {
      _saidListening = true;
      unawaited(_tellHeadset((headset) => headset.playListening()));
    }
    _changed();
  }

  bool get isReady => _session?.state is LiveOngoing && !isStarting;

  void _openSheet() {
    if (_isSheetOpen || _openingSheet != null) return;
    final opening = _openingSheet = Completer<void>();
    final timer = _startTimer(longestSheetOpening, _sheetArrived);
    unawaited(
      opening.future.whenComplete(() {
        timer.cancel();
        _openingSheet = null;
        // Apollo has opened instead, or the device is locked.
        if (_isSheetOpen || !_isChatOn) return;
        _isChatOn = false;
        _changed();
      }),
    );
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
    _talk.dispose();
    _liveTalk.dispose();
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
