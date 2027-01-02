import 'dart:async';

import 'package:apollo/android_control/domain/android_control_ports.dart';
import 'package:apollo/android_control/domain/device_bridge.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/auto_dismiss_controller.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/device_task.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/headset_button.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter/foundation.dart';

/// A chat to open in Apollo, or a new one, and what to tell the user there.
/// Its first message then gets `newConversationId`, if there is one.
typedef AssistantAppRequest = ({
  String? conversationId,
  String? newConversationId,
  String? notice,
});

typedef _Draft = ({String text, List<OutgoingAttachment> attachments});

typedef _Look = ({bool reachesBottomEdge, OrbPlace? seat});

final class _Question({
  required final ChatController chat,
  required final Set<String> earlierIds,
}) {
  bool started = false;
}

/// A chat that was left while Hermes had yet to answer a question from here.
final class _Errand({
  required final ChatController chat,
  required final _Question? question,
  required final Future<void> delivery,
}) {
  bool _wasWorking = chat.isActiveConversationWorking;

  /// Whether a turn ended. Without a connection that isn't known yet.
  bool hasEnded = false;

  bool get needsConnection =>
      chat.isActiveConversationWorking ||
      (question != null && !chat.isConnected);

  void follow() {
    final isWorking = chat.isActiveConversationWorking;
    if (isWorking && !_wasWorking) question?.started = true;
    if (!isWorking && _wasWorking && chat.isConnected) hasEnded = true;
    _wasWorking = isWorking;
  }

  void dispose() => unawaited(delivery.whenComplete(chat.dispose));
}

final _queueCommand = RegExp(r'^\s*/queue\s');

final class AssistantController({
  required final ChatController Function() _createChat,
  required final AssistantPlatform _platform,
  required final AssistantPreferencesRepository _preferences,
  required final bool Function() _isPaired,
  required final ChatShelf shelf,
  required final LastAssistantView _lastView,
  required final AppearanceController _appearance,

  /// Null where Hermes can't operate the device itself.
  required AndroidControlPorts? androidControl,
  required final AssistantLive _live,

  /// What can be started from the sheet.
  required final List<CallKind> callKinds,
  required final AutoDismissController _autoDismiss,
  required final Timer Function(Duration delay, void Function() onDone)
  _startTimer,
}) extends ChangeNotifier {
  this {
    _chat = _createChat()..addListener(_scheduleUpdate);
    _bridge = DeviceBridge(
      requests: _chat.deviceRequests,
      control: androidControl,
      capture: _capture,
      currentTask: () => _deviceTask,
      screenAccess: () =>
          (isWanted: _mayShowScreen, isAllowed: _hasScreenAccess),
      loadScreenAccess: _loadScreenAccess,
      onChanged: _changed,
    );
    _deletions = _chat.deletedConversations.listen(_unshelve);
    _live.addListener(_followLive);
    _appearance.addListener(_render);
    _autoDismiss.addListener(_dismissIdleChats);
  }

  bool _wantsSettings = false;
  final _appRequests = StreamController<AssistantAppRequest>.broadcast(
    sync: true,
  );

  StreamSubscription<AssistantEvent>? _events;
  StreamSubscription<HeadsetEvent>? _headsetEvents;
  late final DeviceBridge _bridge;
  late final StreamSubscription<String> _deletions;
  late ChatController _chat;
  String? _lastId;
  Future<void> _delivery = Future.value();

  /// What was not sent yet in the chats that are not open, by their id. The one
  /// of the new chat has none.
  Map<Object?, _Draft> _drafts = {};
  String? _lookedAtId;

  /// The chats of the row that Hermes works in or waits for an answer in.
  /// Without a connection, these are the ones Apollo last knew of.
  Set<String> _busyIds = const {};
  Set<String> _unreadIds = const {};
  Timer? _untilIdle;

  /// Whether the last chat left the row by itself, which leaves the bubble on
  /// the screen.
  bool _rowRanOut = false;
  bool _updateScheduled = false;
  bool _isDisposed = false;

  bool _isOpen = false;
  OrbPlace? _heldBubble;

  /// False once the gesture opened the assistant, until something is asked or
  /// answered, or another chat joins the row.
  bool _keepsBubble = true;
  bool _isOpeningLive = false;
  bool _asksInApp = false;
  int _openings = 0;
  int _asked = 0;
  AssistantPlace _place = AssistantPlace.chat;

  /// Whether [_chat] and [_place] are the last view. They aren't after a start,
  /// until the assistant opens again.
  bool _showsLastView = false;
  bool _offersScreenAccess = false;
  bool _mayShowScreen = false;
  bool _hasScreenAccess = false;
  bool _mayOfferScreenAccess = false;
  _Look? _look;
  AssistantFrame? _rendered;

  final _questions = <_Question>[];
  final _errands = <_Errand>[];

  /// What was asked here, in that order and in any chat.
  final _askedMessageIds = <String>{};

  /// Those of them that were said in a Live call.
  final _spokenMessageIds = <String>{};
  bool _wasWorking = false;
  bool _isStopping = false;

  /// What was still on its way to Hermes when the user stopped the work.
  final _unsentAtStop = <String>{};
  ValueListenable<List<ActivityStep>>? _liveSteps;

  /// The chat last used here, whose waiting question the bubble tells of. Null
  /// when that is one Hermes doesn't have yet.
  String? get lastConversationId {
    if (_lastChat.activeConversationId case final id? when shelf.contains(id)) {
      return id;
    }
    final page = _chat.page;
    return _question != null ||
            page.draft.isNotEmpty ||
            page.draftAttachments.isNotEmpty
        ? null
        : _lastId ?? _newestId;
  }

  /// The newest chat of the row, or of all until one was used here.
  String? get _newestId => _chat.conversations
      .where((chat) => !shelf.wasUsed || shelf.contains(chat.id))
      .firstOrNull
      ?.id;

  /// Replaced for every new chat. The old one is disposed.
  ChatController get chat => _chat;

  /// The assistant gesture was used in Apollo, which should start a new chat.
  /// Or a Live call ended there, which should show its chat.
  Stream<AssistantAppRequest> get appRequests => _appRequests.stream;

  bool get isOpen => _isOpen;

  /// Where the bubble waits for the platform while the sheet closes, or null.
  OrbPlace? get heldBubble => _heldBubble;

  AssistantSystem get system => _platform.system;

  bool get isPaired => _isPaired();

  bool get isLive => _live.isOn;

  /// The card was opened to talk rather than to type.
  bool get opensInLive => _isOpeningLive || isLive || _live.isPreparing;

  /// Apollo has to show [liveNotice] or the introduction, as no card is open.
  bool get asksInApp => _asksInApp && (isIntroducingLive || liveNotice != null);

  bool get isLiveStarting => _live.isStarting;

  /// Of the call that is on, or else of the last one that was asked for.
  CallKind get callKind => _live.kind;

  /// The chat of the last call and what it doesn't show itself.
  ValueListenable<LiveTalk?> get liveTalk => _live.liveTalk;

  /// Whether the user types beside the call, which goes on with the card open.
  bool get isLiveChatOn => _live.isChatOn;

  /// What of the call the open chat doesn't show itself.
  ValueListenable<List<SpokenLine>>? get talk =>
      _showsLiveChat && _live.talk.value.isNotEmpty ? _live.talk : null;

  bool get _showsLiveChat {
    final id = _chat.activeConversationId ?? _chat.page.newConversationId;
    return isLive &&
        id != null &&
        id == _live.conversationId &&
        _place == AssistantPlace.chat;
  }

  /// Whether a tap makes the call hear the user again.
  bool get isLiveMuted => !(_live.look?.hearsUser ?? true);

  /// The chat of the Live call.
  String? get liveConversationId => _live.conversationId;

  /// The chat whose news the voice is telling.
  String? get tellingConversationId => _live.tellingConversationId;

  /// Why the last Live call ended.
  LiveNotice? get liveNotice => _live.notice;

  /// The card explains Live before the first call.
  bool get isIntroducingLive => _live.isIntroducing;

  /// Whether a call would fail as things are. [startLive] then says why.
  bool isLiveBlocked(CallKind kind) => _live.isBlocked(kind);

  /// Counts the openings, so that each one starts with a fresh sheet.
  int get openings => _openings;

  /// Counts the questions, however they were asked.
  int get asked => _asked;

  bool get isNewChat =>
      _chat.activeConversationId == null && _chat.activeInboxCard == null;

  /// What the sheet's card shows.
  AssistantPlace get place => _place;

  /// Hermes tried to look at the screen, which the system doesn't allow yet.
  bool get offersScreenAccess => _offersScreenAccess;

  /// The chat Hermes may look at the screen for, which doesn't have to be the
  /// open one. That lasts only as long as Hermes works on a question that was
  /// asked here.
  String? get screenConversationId => _bridge.offer?.conversationId;

  /// Whether Hermes may also operate the device for that chat.
  bool get canControlAndroid => _bridge.offer?.canControlAndroid ?? false;

  /// Hermes still waits for a look or an action.
  bool get isScreenInUse => _bridge.isAnswering;

  AssistantMood get mood =>
      _busyChat == null ? AssistantMood.resting : AssistantMood.working;

  /// The chat that the bubble on the edge of the screen stands for.
  ChatController get _edgeChat => _busyChat ?? _lastChat;

  /// The chat last used here, also while it waits for an answer and Hermes
  /// works in another one.
  ChatController get _lastChat =>
      _isOpen || _isWorking ? _chat : _answeringChat ?? _chat;

  /// Where Hermes works without waiting for the user. The open sheet only
  /// stands for its own chat.
  ChatController? get _busyChat {
    if (_isWorking && _chat.activePrompt == null) return _chat;
    if (_isOpen) return null;
    return _latestAnsweringChat((chat) => chat.activePrompt == null);
  }

  /// Whether the sheet moved on to a new chat that nothing was asked in yet.
  bool get _hasUnusedChat =>
      _chat.activeConversationId == null && _question == null;

  bool get needsConnection {
    final question = _question;
    if (isLive || _chat.isActiveConversationWorking) return true;
    if (_hasWaitingMessage(_chat)) return true;
    if (_errands.any(
      (errand) =>
          errand.needsConnection ||
          _awaits(errand.question) ||
          _hasWaitingMessage(errand.chat),
    )) {
      return true;
    }
    return question != null &&
        !_answerTo(question).failed &&
        (!question.started || !_chat.connectionSnapshot.isConnected);
  }

  _Question? get _question => _questions.lastOrNull;

  bool get _awaitsTurn => _awaits(_question);

  bool _awaits(_Question? question) {
    if (question == null || question.started) return false;
    final (:failed, :reply) = _answerTo(question);
    return !failed && reply == null;
  }

  bool get _isWorking => !_isStopping && _worksIn(_chat, _question);

  bool _worksIn(ChatController chat, _Question? question) =>
      chat.isActiveConversationWorking ||
      (_awaits(question) && !chat.connectionSnapshot.isUnreachable);

  /// Where Hermes works on the latest question that was asked here and not on
  /// another device.
  ChatController? get _answeringChat => _latestAnsweringChat((_) => true);

  ChatController? _latestAnsweringChat(bool Function(ChatController) test) {
    final chats = {
      for (final errand in _errands)
        if (_worksIn(errand.chat, errand.question) && test(errand.chat))
          _currentQuestionId(errand.chat): errand.chat,
      if (_isWorking && test(_chat)) _currentQuestionId(_chat): _chat,
    };
    for (final id in _askedMessageIds.toList().reversed) {
      if (chats[id] case final chat?) return chat;
    }
    return null;
  }

  DeviceTask? get _deviceTask => _live.deviceTaskBesides(_typedTask);

  DeviceTask? get _typedTask {
    final chat = _answeringChat;
    if (chat == null) return null;
    final id = _currentQuestionId(chat);
    final conversationId = chat.activeConversationId;
    return id == null || conversationId == null
        ? null
        : (id: id, conversationId: conversationId);
  }

  bool _isAnswering(ChatController chat) =>
      chat.isActiveConversationWorking &&
      _askedMessageIds.contains(_currentQuestionId(chat));

  /// The question Hermes works on, or is about to.
  String? _currentQuestionId(ChatController chat) {
    if (!chat.isActiveConversationWorking) {
      return chat.activeTimeline.reversed.map(_questionId).nonNulls.firstOrNull;
    }
    final id = chat.activeTurnMessageId;
    final recorded = chat.activeTimeline.reversed
        .whereType<PersistedMessageEntry>()
        .map(_questionId)
        .nonNulls;
    // Another device and a Live call can add to a turn. A new question starts
    // its turn just before the chat shows it as recorded.
    final latest = recorded.firstOrNull;
    final wasAdded =
        !_askedMessageIds.contains(latest) ||
        _spokenMessageIds.contains(latest);
    return recorded.contains(id) && wasAdded ? latest : id;
  }

  String? get _title {
    final chat = _edgeChat;
    if (chat != _chat || !_hasUnusedChat) {
      return resolveConversationDisplayTitle(chat.activeConversation);
    }
    final last = _chat.conversations.where((chat) => chat.id == _lastId);
    if (last.isNotEmpty) return resolveConversationDisplayTitle(last.first);
    // Without a call or a chat, the platform would take the bubble away.
    return _live.isSaving || _rowRanOut ? defaultConversationTitle : null;
  }

  Future<void> initialize() {
    _events = _platform.events.listen(_receive);
    _headsetEvents = _live.headsetEvents.listen(_receiveHeadset);
    return _request(_platform.state);
  }

  void layout({required bool reachesBottomEdge, required OrbPlace? seat}) {
    _look = (reachesBottomEdge: reachesBottomEdge, seat: seat);
    _render();
  }

  Future<AssistantEntrance?> enter() async {
    try {
      return await _platform.handover?.enter();
    } on AssistantFailure {
      return null;
    }
  }

  Future<void> takeOver() =>
      _request(() async => await _platform.handover?.takeOver());

  Future<void> showFlight(OrbPlace place, {required bool isLanded}) => _request(
    () async => await _platform.handover?.showFlight(place, isLanded: isLanded),
  );

  Future<void> giveBack() =>
      _request(() async => await _platform.handover?.giveBack());

  Future<void> touchBubble() => _request(_platform.touchBubble);

  /// Starts a call in the open chat, or in a new one. False when none
  /// starts: the open card then says why, or first explains Live and asks for
  /// the microphone. After [AssistantRequestedInApp], Apollo does so.
  Future<bool> startLive({
    CallKind kind = CallKind.live,
    bool allowsBubble = false,
  }) async {
    _isOpeningLive = true;
    try {
      final starts = await _startLive(kind, allowsBubble: allowsBubble);
      if (starts) _asksInApp = false;
      return starts;
    } finally {
      _isOpeningLive = false;
      _changed();
    }
  }

  Future<bool> _startLive(CallKind kind, {required bool allowsBubble}) async {
    if (isLive || !_isPaired()) return false;
    _offersScreenAccess = false;
    return await _live.start(
      kind,
      conversationId: () =>
          _place == AssistantPlace.chat ? _chat.activeConversationId : null,
      callbacks: _liveCallbacks,
      allowsBubble: allowsBubble,
    );
  }

  void _receiveHeadset(HeadsetEvent event) => switch (event) {
    HeadsetEvent.pressed => _startFromHeadset(),
    HeadsetEvent.released => _live.releaseHeadset(),
  };

  void _startFromHeadset() {
    if (!_isPaired()) return _live.refuseHeadset();
    unawaited(_prepareScreenAccess());
    unawaited(_live.startFromHeadset(_liveCallbacks));
  }

  LiveCallbacks get _liveCallbacks => (
    deviceAccess: () => _deviceAccess,
    onRequestSent: _followLiveRequest,
    onStopAsked: _followLiveStop,
    onSavedAlone: _followSavedCall,
  );

  /// What to tell Hermes with a request. Even if the system blocks the screen:
  /// a failed look is what offers to fix that.
  DeviceAccess get _deviceAccess => _live.isPilotOn
      ? (canShowScreen: false, canControlAndroid: false)
      : (
          canShowScreen: _mayShowScreen,
          canControlAndroid: _bridge.canControlAndroid,
        );

  Future<void> acceptLiveIntroduction() async {
    await _live.acceptIntroduction();
    await startLive(kind: callKind);
  }

  void declineLiveIntroduction() => _live.declineIntroduction();

  /// Closes what [asksInApp] is about.
  void dismissLiveQuestion() {
    if (!_asksInApp) return;
    _asksInApp = false;
    _live.dismissNotice();
    declineLiveIntroduction();
  }

  Future<void> remedyLive(LiveRemedy remedy) async {
    switch (remedy) {
      case LiveRemedy.retry || LiveRemedy.allowMicrophone:
        await startLive(kind: callKind);
      case LiveRemedy.allowBubble:
        await startLive(kind: callKind, allowsBubble: true);
      case LiveRemedy.openSettings:
        await _request(_platform.openMicrophoneSettings);
      case LiveRemedy.allowScreen:
        await _request(_platform.openScreenSettings);
      case LiveRemedy.turnOnControl:
        await _openControlSettings();
    }
  }

  Future<void> _openControlSettings() async {
    try {
      await _platform.openControlSettings();
    } on AssistantFailure {
      return;
    }
    // The card would cover them.
    await close();
  }

  void hangUpLive() => _live.hangUp();

  void toggleLiveMute() => _live.toggleMute();

  void toggleLiveChat() => _live.toggleChat();

  /// The user is busy in the card, which keeps a quiet call going.
  void noteActivity() => _live.noteActivity();

  void _followLive() {
    if (_live.isReady) _keepsBubble = true;
    _joinNewChat();
    _changed();
  }

  /// What the user types first during a call starts the chat of the call.
  void _joinNewChat() {
    if (!isNewChat) return;
    final id = _live.conversationId;
    _chat.page.newConversationId = id == null || _chat.knowsConversation(id)
        ? null
        : id;
  }

  void _showLiveChat() {
    _place = AssistantPlace.chat;
    _showsLastView = true;
    final id = _live.conversationId;
    if (id != null && _chat.knowsConversation(id)) return openConversation(id);
    if (!isNewChat) startNewChat();
    _joinNewChat();
  }

  /// Hermes may go on with it after the call, as if it had been typed here.
  void _followLiveRequest(String conversationId, String messageId) {
    if (!_isOpen) {
      openConversation(conversationId);
    } else if (isLiveChatOn) {
      _shelve(conversationId);
    }
    _askedMessageIds.add(messageId);
    _spokenMessageIds.add(messageId);
    _changed();
  }

  /// Shows it unless the user has moved on.
  void _followSavedCall(String conversationId) {
    final page = _chat.page;
    final isUntouched =
        isNewChat && page.draft.isEmpty && page.draftAttachments.isEmpty;
    final isInOtherCall = isLive && liveConversationId != conversationId;
    if (isInOtherCall || (_isOpen && !isUntouched)) return;
    openConversation(conversationId);
  }

  /// Takes the device back at once, also for what was typed in that chat.
  void _followLiveStop(String conversationId, Set<String> messageIds) {
    final chats = [_chat, for (final errand in _errands) errand.chat];
    _askedMessageIds.removeAll({
      ...messageIds,
      for (final chat in chats)
        if (chat.activeConversationId == conversationId) ...[
          _currentQuestionId(chat),
          ...chat.activeTimeline.map(_questionId),
        ],
    });
    _changed();
  }

  Future<bool> submit(
    String text, {
    List<OutgoingAttachment> attachments = const [],
  }) => _send(_ask(), text, attachments);

  Future<bool> respondToPrompt(String promptId, ChatPromptResponse response) {
    _keepBubble();
    return _chat.respondToPrompt(promptId, response);
  }

  Future<void> retryOutboxMessage(String clientMessageId) {
    _keepBubble();
    _unsentAtStop.remove(clientMessageId);
    return _chat.retryOutboxMessage(clientMessageId);
  }

  Future<void> retryFailedTurn() {
    _keepBubble();
    return _chat.retryActiveFailedTurn();
  }

  void _keepBubble() {
    _keepsBubble = true;
    _changed();
  }

  /// Takes a queued message back into the draft of its chat.
  Future<List<OutgoingAttachment>?> takeQueuedMessage(
    PendingChatMessage message,
  ) async {
    final chat = _chat;
    final drafts = _drafts;
    final files = await chat.takeQueuedMessage(message);
    if (files != null && chat != _chat) {
      _putBack(drafts, chat, message.text, files);
    }
    return files;
  }

  /// Completes once nothing is on its way out of the draft anymore, so that it
  /// can move elsewhere.
  Future<void> settle() => _delivery;

  Future<void> stopWork() async {
    _isStopping = true;
    _unsentAtStop.addAll([
      ..._chat.activeTimeline.where(_isQueued).map(_questionId).nonNulls,
      for (final message in _chat.activeSendingMessages)
        message.clientMessageId,
    ]);
    _askedMessageIds
      ..remove(_currentQuestionId(_chat))
      ..removeAll(_unsentAtStop);
    _changed();
    if (_chat.isActiveConversationWorking) await _stopRunningTurn();
  }

  Future<void> close() => _request(_platform.close);

  /// Closes the sheet and takes the bubble away with it.
  Future<void> dismiss() => _request(_platform.dismiss);

  Future<void> openSheet() => _request(_platform.openSheet);

  Future<void> turnOff() async {
    _live.hangUp();
    await dismiss();
  }

  Future<void> openApp() async {
    if (!await _request(_platform.openApp)) _wantsSettings = false;
    _live.leaveChat();
  }

  /// Goes over to Apollo, which shows its settings once the sheet is closed.
  Future<void> openSettings() async {
    _wantsSettings = true;
    await openApp();
  }

  /// Whether Apollo has to show its settings now. True only once.
  bool takeSettingsRequest() {
    if (_isOpen || !_wantsSettings) return false;
    _wantsSettings = false;
    return true;
  }

  Future<bool> openLink(Uri uri) async {
    try {
      return await _platform.openLink(uri);
    } on AssistantFailure {
      return false;
    }
  }

  /// Drops everything that belongs to the gateway Apollo was paired with.
  void unpair() {
    _live.hangUp();
    _drafts = {};
    _chat.page.fillDraft('', attachments: const []);
    _forgetChat();
    shelf.clear();
    if (_isOpen) unawaited(openApp());
  }

  void startNewChat() {
    _showChat(_createChat());
    _joinNewChat();
    _changed();
  }

  void openConversation(String id, {int? messageId}) {
    if (!shelf.contains(id)) _keepsBubble = true;
    if (_chat.activeConversationId == id && messageId == null) {
      _shelve(id);
      showPlace(AssistantPlace.chat);
      return;
    }
    _showChat(_createChat()..openConversation(id, messageId: messageId));
    _changed();
  }

  /// Takes a chat out of the row, which leaves the chat itself as it is.
  void closeChat(String id) => _closeChats([id]);

  void _closeChats(List<String> ids) {
    ids.forEach(_unshelve);
    if (_place == AssistantPlace.chat &&
        ids.contains(_chat.activeConversationId)) {
      startNewChat();
    } else {
      _changed();
    }
  }

  /// Not while the row is in sight, so that no chat moves away from the user.
  void _dismissIdleChats() {
    _untilIdle?.cancel();
    _untilIdle = null;
    final limit = _autoDismiss.after;
    if (limit == null || _isOpen) return;
    _followUnreadChats();
    final idle = [
      for (final id in shelf.ids)
        if (_timeLeft(id, limit) <= Duration.zero) id,
    ];
    if (idle.isNotEmpty) {
      _rowRanOut = idle.length == shelf.ids.length;
      _closeChats(idle);
    }
    _awaitIdleChat();
  }

  void _awaitIdleChat() {
    final limit = _autoDismiss.after;
    if (_untilIdle != null || limit == null || _isOpen) return;
    Duration? next;
    for (final id in shelf.ids) {
      final left = _timeLeft(id, limit);
      if (next == null || left < next) next = left;
    }
    if (next != null) _untilIdle = _startTimer(next, _dismissIdleChats);
  }

  Duration _timeLeft(String id, Duration limit) {
    if (id == liveConversationId ||
        _busyIds.contains(id) ||
        _unreadIds.contains(id)) {
      return limit;
    }
    final chat = _chat.conversations.where((chat) => chat.id == id).firstOrNull;
    return shelf.timeLeft(id, limit: limit, lastMessageAt: chat?.updatedAt);
  }

  void _followBusyChats() {
    final isKnown = _chat.conversationsSynced;
    _busyIds = {
      for (final id in shelf.ids)
        if (_chat.isConversationWorking(id) ||
            _chat.waitingPromptFor(id) != null ||
            (!isKnown && _busyIds.contains(id)))
          id,
    };
  }

  /// Reading a chat counts as a look at it, wherever the user does that.
  void _followUnreadChats() {
    final unread = shelf.ids.where(_chat.isConversationUnread).toSet();
    _unreadIds.difference(unread).forEach(shelf.noteLook);
    _unreadIds = unread;
  }

  /// The user looks at a chat until something else is shown.
  void _followLook() {
    final id = _isOpen && _place == AssistantPlace.chat
        ? _chat.activeConversationId
        : null;
    if (id == _lookedAtId) return;
    if (_lookedAtId case final left?) shelf.noteLook(left);
    _lookedAtId = id;
  }

  void openInboxCard(InboxCard card) {
    if (card.conversationId case final id?) return openConversation(id);
    _showChat(_createChat()..openInboxCard(card));
    _changed();
  }

  void showPlace(AssistantPlace place) {
    if (_place == place) return;
    _place = place;
    _update();
  }

  /// A picture the user wants to attach, whatever Hermes itself may see.
  Future<Uint8List> takeScreenshot() async {
    try {
      await _readScreenAccess(_platform.requestScreenAccess);
      return (await _platform.capture()).image;
    } on ScreenCaptureFailure catch (reason) {
      throw AttachmentSelectionException(switch (reason) {
        ScreenCaptureFailure.denied =>
          'Allow Apollo to see your screen to take a screenshot.',
        ScreenCaptureFailure.blocked => 'This app doesn’t allow screenshots.',
        ScreenCaptureFailure.closed ||
        ScreenCaptureFailure.failed => 'Couldn’t take a screenshot. Try again.',
      });
    }
  }

  /// The user can take the access away without the system telling.
  Future<ScreenCapture> _capture() async {
    try {
      return await _platform.capture();
    } on ScreenCaptureFailure catch (reason) {
      if (reason == ScreenCaptureFailure.denied) _hasScreenAccess = false;
      rethrow;
    }
  }

  Future<void> checkScreenAccess() async {
    if (!_isOpen) return;
    await _readScreenAccess(_platform.state);
    _changed();
  }

  Future<void> allowScreenAccess() async {
    await _readScreenAccess(_platform.requestScreenAccess);
    _changed();
  }

  void _receive(AssistantEvent event) {
    final opensLiveChat = _live.opensChat;
    final isChatOn = _live.isChatOn;
    _live.receive(event);
    switch (event) {
      case AssistantOpened(
        :final resume,
        :final startsOver,
        :final conversationId,
      ):
        _heldBubble = null;
        _wantsSettings = false;
        final keepsCall = isChatOn && resume;
        if (keepsCall) {
          _showLiveChat();
        } else if (opensLiveChat) {
          _place = AssistantPlace.chat;
        }
        _open(
          resume: resume,
          startsOver: startsOver,
          conversationId: opensLiveChat || keepsCall ? null : conversationId,
        );
      case AssistantLeaving(:final bubble):
        _heldBubble = bubble;
        _changed();
      case AssistantClosed():
        _heldBubble = null;
        _isOpen = false;
        _offersScreenAccess = false;
        _changed();
        _dismissIdleChats();
      case AssistantDismissed():
        _putChatAway();
        _emptyRow();
      case AssistantRequestedInApp() when opensLiveChat || isChatOn:
        if (isChatOn) _showLiveChat();
        _appRequests.add((
          conversationId: _chat.activeConversationId,
          newConversationId: _chat.page.newConversationId,
          notice: _live.takeNotice()?.text,
        ));
      case AssistantRequestedInApp():
        unawaited(_startInApp());
      case BubbleTouched() || ApprovalAnswered():
        break;
    }
  }

  /// If no call starts, a new chat opens there, with the reason above it.
  Future<void> _startInApp() async {
    if (asksInApp) return;
    if (_live.startsWithGesture && !isLive) {
      unawaited(_prepareScreenAccess());
      startNewChat();
      if (await startLive()) return;
      _asksInApp = true;
    }
    if (_isDisposed) return;
    _appRequests.add((
      conversationId: null,
      newConversationId: null,
      notice: null,
    ));
    _changed();
  }

  /// Takes the device back from what was said in a call. Hermes may finish what
  /// was typed, with the device if it needs that.
  void _putChatAway() {
    _askedMessageIds.removeAll(_spokenMessageIds);
    _spokenMessageIds.clear();
    _showChat(_createChat());
    _errands.removeWhere((errand) {
      if (_isPending(errand)) return false;
      _dropErrand(errand);
      return true;
    });
    _lastId = null;
    _changed();
  }

  void _dropErrand(_Errand errand) {
    errand.chat.removeListener(_scheduleUpdate);
    errand.dispose();
  }

  void _forgetChat() {
    _showChat(_createChat());
    for (final errand in _errands) {
      errand.dispose();
    }
    _errands.clear();
    _askedMessageIds.clear();
    _spokenMessageIds.clear();
    _rowRanOut = false;
    _lastId = null;
    _changed();
  }

  void _emptyRow() {
    shelf.empty();
    _rowRanOut = false;
    _lastId = null;
  }

  void _open({
    required bool resume,
    required bool startsOver,
    required String? conversationId,
  }) {
    if (!_isPaired()) {
      unawaited(openApp());
      return;
    }
    _dismissIdleChats();
    final wasOpen = _isOpen;
    if (!wasOpen) {
      _openings++;
      _keepsBubble = resume;
    }
    _isOpen = true;
    _asksInApp = false;
    _rendered = null;
    _mayOfferScreenAccess = false;
    unawaited(_prepareScreenAccess());
    if (!resume && _live.startsWithGesture) {
      _isOpeningLive = true;
      startNewChat();
      unawaited(startLive());
      return;
    }
    switch (conversationId) {
      case null when startsOver:
        startNewChat();
      case null:
        _showLastView();
      case inboxConversationId:
        _showsLastView = true;
        _place = AssistantPlace.inbox;
      case final id:
        openConversation(id);
    }
    // The sheet was on its way out, which took the keyboard away. A new chat
    // brings it back.
    final isChat = _place == AssistantPlace.chat;
    if (wasOpen && isChat && isNewChat && _question == null) startNewChat();
    if (isChat) _chat.setAtBottom(_chat.page, atBottom: true);
    _update();
  }

  void _showLastView() {
    if (_showsLastView) return;
    final view = _lastView.value;
    if (view?.conversationId case final id?) return openConversation(id);
    _showsLastView = true;
    _place = view?.place ?? AssistantPlace.chat;
  }

  void _rememberView() {
    if (!_showsLastView) return;
    final showsChat = _place == AssistantPlace.chat;
    final id = showsChat ? _chat.activeConversationId : null;
    // Only the Inbox can bring back a card that has no chat yet.
    final showsCard = showsChat && id == null && _chat.activeInboxCard != null;
    _lastView.remember((
      place: showsCard ? AssistantPlace.inbox : _place,
      conversationId: id,
    ));
  }

  Future<bool> _request(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on AssistantFailure {
      return false;
    }
  }

  Future<void> _prepareScreenAccess() async {
    await _loadScreenAccess();
    await _bridge.refresh();
    _mayOfferScreenAccess = true;
    _update();
  }

  Future<void> _loadScreenAccess() async {
    final mayShowScreen = await _preferences.maySeeScreen();
    await _readScreenAccess(_platform.state);
    _mayShowScreen = mayShowScreen;
  }

  Future<void> _readScreenAccess(
    Future<AssistantState> Function() request,
  ) async {
    try {
      _hasScreenAccess = (await request()).screenAccess;
    } on AssistantFailure {
      _hasScreenAccess = false;
    }
    if (_hasScreenAccess) _offersScreenAccess = false;
  }

  void _offerScreenAccess() {
    if (!_mayShowScreen ||
        _hasScreenAccess ||
        !_mayOfferScreenAccess ||
        !_isAnswering(_chat)) {
      return;
    }
    final steps = _chat.activeLiveActivitySteps?.value ?? const [];
    final wasRefused = steps.any(
      (step) => resolveScreenLook(step)?.status == ActivityStepStatus.failed,
    );
    if (!wasRefused) return;
    _mayOfferScreenAccess = false;
    _offersScreenAccess = true;
  }

  void _showChat(ChatController next) {
    _storeDraft();
    _place = AssistantPlace.chat;
    _showsLastView = true;
    _offersScreenAccess = false;
    final previous = _chat..removeListener(_scheduleUpdate);
    final errand = _Errand(
      chat: previous,
      question: _question,
      delivery: _delivery,
    );
    if (!_isStopping && _isPending(errand)) {
      _errands.add(errand);
      previous.addListener(_scheduleUpdate);
    } else {
      errand.dispose();
    }
    _questions.clear();
    _isStopping = false;
    _unsentAtStop.clear();
    if (!_wasClosed(_chat)) _lastId = _chat.activeConversationId ?? _lastId;
    _wasWorking = next.isActiveConversationWorking;
    _delivery = Future.value();
    _chat = next..addListener(_scheduleUpdate);
    if (next.activeConversationId case final id?) _shelve(id);
    _restoreDraft();
  }

  void _shelve(String id) {
    _rowRanOut = false;
    shelf.add(id);
  }

  void _unshelve(String id) {
    shelf.remove(id);
    if (_lastId == id) _lastId = _newestId;
    if (_lastView.value?.conversationId == id) _lastView.remember(newChatView);
  }

  /// Whether the user took this chat out of the row, perhaps while a list was
  /// shown in its place.
  bool _wasClosed(ChatController chat) {
    final id = chat.activeConversationId;
    return id != null && !shelf.contains(id);
  }

  Object? _draftKey(ChatController chat) =>
      chat.activeConversationId ?? chat.page.reply?.cardId;

  void _storeDraft() {
    final page = _chat.page;
    if (page.draft.isEmpty && page.draftAttachments.isEmpty) return;
    _drafts[_draftKey(_chat)] = (
      text: page.draft,
      attachments: page.draftAttachments,
    );
  }

  void _restoreDraft() {
    final draft = _drafts.remove(_draftKey(_chat));
    if (draft == null) return;
    _chat.page.fillDraft(draft.text, attachments: draft.attachments);
  }

  /// Returns a message to the draft of the [chat] it was meant for.
  void _putBack(
    Map<Object?, _Draft> drafts,
    ChatController chat,
    String text,
    List<OutgoingAttachment> attachments,
  ) {
    final key = _draftKey(chat);
    if (drafts == _drafts && key == _draftKey(_chat)) {
      _addToDraft(text, attachments);
      return;
    }
    final draft = drafts[key];
    drafts[key] = (
      text: _joinLines(draft?.text ?? '', text),
      attachments: [...?draft?.attachments, ...attachments],
    );
  }

  void _addToDraft(String text, List<OutgoingAttachment> attachments) {
    final page = _chat.page;
    page.fillDraft(
      _joinLines(page.draft, text),
      attachments: [...page.draftAttachments, ...attachments],
    );
  }

  _Question _ask() {
    _live.dismissNotice();
    _offersScreenAccess = false;
    _isStopping = false;
    _unsentAtStop.clear();
    final question = _Question(
      chat: _chat,
      earlierIds: _chat.activeTimeline.map(_questionId).nonNulls.toSet(),
    );
    _questions.add(question);
    _asked++;
    _keepsBubble = true;
    return question;
  }

  Future<bool> _send(
    _Question question,
    String text,
    List<OutgoingAttachment> attachments,
  ) async {
    question.started = isSlashCommandText(text);
    _changed();
    final delivery = _delivery.then(
      (_) => _deliver(question, text, attachments),
    );
    _delivery = delivery.then((_) {}, onError: (_) {});
    final drafts = _drafts;
    var sent = false;
    try {
      return sent = await delivery;
    } finally {
      if (sent) {
        _forgetQuestionsBefore(question);
      } else {
        _putBack(drafts, question.chat, text, attachments);
        for (final errand in _errands) {
          if (errand.question == question) errand.hasEnded = true;
        }
        question.started = true;
        _questions.remove(question);
      }
      _update();
    }
  }

  void _forgetQuestionsBefore(_Question question) {
    final index = _questions.indexOf(question);
    if (index > 0) _questions.removeRange(0, index);
  }

  Future<bool> _deliver(
    _Question question,
    String text,
    List<OutgoingAttachment> attachments,
  ) async {
    final chat = question.chat;
    final isCommand = isSlashCommandText(text);
    if (chat.activePrompt case final prompt? when !isCommand) {
      final content = prompt.content;
      final canAnswer =
          attachments.isEmpty &&
          content is ChatQuestionPrompt &&
          content.acceptsText;
      if (!canAnswer ||
          !await chat.respondToPrompt(
            prompt.promptId,
            ChatFreeTextResponse(text),
          )) {
        return false;
      }
      question
        ..earlierIds.clear()
        ..started = true;
      return true;
    }
    // Hermes handles most commands inside the turn it is working on, which may
    // have been asked for on another device.
    final joinsOtherTurn =
        isCommand &&
        chat.isActiveConversationWorking &&
        !_isAnswering(chat) &&
        !_queueCommand.hasMatch(text);
    // Whether it gets a turn of its own depends on Hermes's busy mode.
    if (chat.isActiveConversationWorking &&
        !chat.isActiveConversationStopping) {
      question.started = true;
    }
    final isNew = chat.activeConversationId == null;
    final (:canShowScreen, :canControlAndroid) = _deviceAccess;
    final id = await chat.enqueueMessage(
      text,
      attachments: attachments,
      canShowScreen: canShowScreen,
      canControlAndroid: canControlAndroid,
    );
    if (id == null) return false;
    final isDismissed =
        chat != _chat && !_errands.any((errand) => errand.chat == chat);
    if (!isDismissed) {
      if (chat.activeConversationId case final id? when isNew) _shelve(id);
      if (!joinsOtherTurn) _askedMessageIds.add(id);
    }
    return true;
  }

  Future<void> _stopRunningTurn() async {
    final chat = _chat;
    final running = _questions.where((question) => question.started).lastOrNull;
    final stopped = await chat.stopActiveTurn();
    if (stopped) _questions.remove(running);
    if (stopped || chat != _chat || _awaitsTurn) return;
    _isStopping = false;
    _changed();
  }

  void _scheduleUpdate() {
    if (_updateScheduled) return;
    _updateScheduled = true;
    scheduleMicrotask(_update);
  }

  void _update() {
    _updateScheduled = false;
    if (_isDisposed) return;
    _followTurn();
    _followErrands();
    if (_isOpen && _place == AssistantPlace.chat) {
      _chat.markVisibleConversationRead();
    }
    _forgetAnsweredQuestions();
    _followLiveSteps();
    _offerScreenAccess();
    _changed();
  }

  void _followLiveSteps() {
    final steps = _chat.activeLiveActivitySteps;
    if (steps == _liveSteps) return;
    _liveSteps?.removeListener(_onLiveStepsChanged);
    _liveSteps = steps?..addListener(_onLiveStepsChanged);
  }

  void _onLiveStepsChanged() {
    final before = _offersScreenAccess;
    _offerScreenAccess();
    if (_offersScreenAccess != before) _changed();
  }

  void _followTurn() {
    final isWorking = _chat.isActiveConversationWorking;
    final hasStarted = isWorking && !_wasWorking;
    if (hasStarted) {
      _questions.where((question) => !question.started).firstOrNull?.started =
          true;
    }
    final wasStopped =
        isWorking && _unsentAtStop.remove(_chat.activeTurnMessageId);
    if (wasStopped) _isStopping = true;
    if (wasStopped || (hasStarted && _isStopping)) {
      unawaited(_stopRunningTurn());
    }
    if (!isWorking && !_awaitsTurn) _isStopping = false;
    _wasWorking = isWorking;
  }

  void _followErrands() {
    _errands.removeWhere((errand) {
      errand.follow();
      if (_hasWaitingMessage(errand.chat)) errand.hasEnded = false;
      if (_isPending(errand) || !_isOver(errand)) return false;
      _dropErrand(errand);
      return true;
    });
  }

  bool _isOver(_Errand errand) {
    if (errand.hasEnded) return true;
    final question = errand.question;
    if (question == null) return false;
    final (:failed, :reply) = _answerTo(question);
    return failed || reply != null;
  }

  bool _isPending(_Errand errand) =>
      _awaits(errand.question) ||
      _isAnswering(errand.chat) ||
      _hasWaitingMessage(errand.chat);

  /// Whether something asked here is on its way to Hermes or in its queue.
  bool _hasWaitingMessage(ChatController chat) =>
      chat.activeTimeline.any(_isQueued) ||
      chat.activePendingMessages.any(
        (message) => _askedMessageIds.contains(message.clientMessageId),
      );

  bool _isQueued(ChatTimelineEntry entry) => switch (entry) {
    OutboxMessageEntry(:final outboxMessage) =>
      outboxMessage.status != OutboxMessageStatus.failed &&
          _askedMessageIds.contains(outboxMessage.clientMessageId),
    PersistedMessageEntry() => false,
  };

  void _forgetAnsweredQuestions() {
    final question = _question;
    if (question == null || _chat.isActiveConversationWorking) return;
    if (_answerTo(question).reply != null) _questions.clear();
  }

  ({bool failed, ChatMessage? reply}) _answerTo(_Question question) {
    ChatMessage? reply;
    for (final entry in question.chat.activeTimeline.reversed) {
      final id = _questionId(entry);
      final isEarlier = question.earlierIds.contains(id);
      switch (entry) {
        case OutboxMessageEntry() when isEarlier:
          continue;
        case OutboxMessageEntry(:final outboxMessage):
          return (
            failed: outboxMessage.status == OutboxMessageStatus.failed,
            reply: null,
          );
        case PersistedMessageEntry(:final message) when id == null:
          if (message.serverMessageId != null) reply ??= message;
        case PersistedMessageEntry():
          return (failed: false, reply: isEarlier ? null : reply);
      }
    }
    return (failed: false, reply: null);
  }

  void _changed() {
    if (_isDisposed) return;
    _rememberView();
    _followLook();
    _followBusyChats();
    _followUnreadChats();
    _awaitIdleChat();
    _bridge.update();
    _render();
    notifyListeners();
  }

  void _render() {
    final live = _live.look;
    // A call can start before the card was ever open, and never goes without
    // its bubble.
    if (live != null) _look ??= (reachesBottomEdge: false, seat: null);
    final look = _look;
    if (look == null) return;
    final frame = (
      mood: mood,
      appearance: _appearance.mode,
      reachesBottomEdge: look.reachesBottomEdge,
      title: _title,
      keepsBubble: _keepsBubble,
      seat: look.seat,
      live: live,
      isChatOn: _live.isChatOn,
      approval: _live.approval,
    );
    if (frame == _rendered) return;
    _rendered = frame;
    unawaited(_showFrame(frame));
  }

  Future<void> _showFrame(AssistantFrame frame) async {
    try {
      await _platform.render(frame);
    } on AssistantFailure {
      _rendered = null;
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_events?.cancel());
    unawaited(_headsetEvents?.cancel());
    _appearance.removeListener(_render);
    _autoDismiss.removeListener(_dismissIdleChats);
    _untilIdle?.cancel();
    _live
      ..removeListener(_followLive)
      ..dispose();
    _bridge.dispose();
    unawaited(_deletions.cancel());
    unawaited(_appRequests.close());
    for (final errand in _errands) {
      errand.dispose();
    }
    _liveSteps?.removeListener(_onLiveStepsChanged);
    _chat.removeListener(_scheduleUpdate);
    unawaited(_delivery.whenComplete(_chat.dispose));
    super.dispose();
  }
}

String _joinLines(String first, String second) =>
    [first, second].where((part) => part.isNotEmpty).join('\n');

String? _questionId(ChatTimelineEntry entry) => switch (entry) {
  OutboxMessageEntry(:final outboxMessage) => outboxMessage.clientMessageId,
  PersistedMessageEntry(:final message)
      when message.role == ChatMessageRole.user =>
    message.clientMessageId ?? entry.stableKey,
  PersistedMessageEntry() => null,
};
