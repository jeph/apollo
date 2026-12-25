import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/attachment_cache.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/domain/held_notices.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/shared/collections/list_equality.dart';

typedef ChatVersionMismatch = ({String deviceId, ProtocolMismatch mismatch});

enum _ConnectTrigger { attach, replace, immediate, automatic }

final class _ReadDelivery {
  new(this.throughId);

  final int throughId;
  int attempts = 0;
  ChatTimerHandle? retry;
}

final class _HistoryQueue {
  Completer<void>? tail;
  final liveIds = <int>{};
  bool missedChange = false;
  bool deleted = false;
}

typedef _OutboxSend = ({Future<void> done, bool isUpload});

typedef _WindowPage = ({
  List<ChatMessage> messages,
  List<IncomingChatMessage> fetched,
  bool hasMore,
});

typedef _WindowPageLoader = Future<_WindowPage> Function(
  int cursor, {
  required bool isNewer,
  required int limit,
});

final class _StreamingDraftBuffer {
  new({
    required this.conversationId,
    required String initialText,
    required this.updatedAt,
    required this.generation,
  }) : hasNonWhitespace = initialText.trimLeft().isNotEmpty {
    _buffer.write(initialText);
  }

  final String conversationId;
  final StringBuffer _buffer = StringBuffer();
  DateTime updatedAt;
  final int generation;
  bool hasNonWhitespace;
  StreamingDraft? _cached;

  void append(String delta, DateTime timestamp) {
    _buffer.write(delta);
    updatedAt = timestamp;
    if (!hasNonWhitespace && delta.trimLeft().isNotEmpty) {
      hasNonWhitespace = true;
    }
    _cached = null;
  }

  StreamingDraft toDraft() => _cached ??= StreamingDraft(
    conversationId: conversationId,
    text: _buffer.toString(),
    updatedAt: updatedAt,
  );
}

final class ChatService implements PhoneRequests {
  new({
    required this._conversations,
    required this._messages,
    required this._outbox,
    required this._localStore,
    required this._gatewayClient,
    required this._attachments,
    required this._idGenerator,
    required this._clock,
    required this._delayScheduler,
    required this._connectivity,
    this._reconnectPolicy = const ChatReconnectPolicy(),
    this._backgroundDisconnectDelay = defaultBackgroundDisconnectDelay,
    this._historyPageSize = defaultMessagePageSize,
  });

  final ConversationRepository _conversations;
  final MessageRepository _messages;
  final OutboxRepository _outbox;
  final ChatLocalStore _localStore;
  final ChatGatewayClient _gatewayClient;
  final AttachmentCache _attachments;
  final ChatIdGenerator _idGenerator;
  final ChatClock _clock;
  final ChatDelayScheduler _delayScheduler;
  final ChatConnectivity _connectivity;
  final ChatReconnectPolicy _reconnectPolicy;
  final Duration _backgroundDisconnectDelay;
  final int _historyPageSize;
  Set<int>? _inboxUpdatesDuringSync;
  Set<String>? _promptUpdatesDuringSync;
  final _suspendedPrompts = <String, ChatActivePrompt>{};
  Set<String>? _conversationUpdatesDuringSync;
  Set<String>? _emojiUpdatesDuringSync;
  Map<String, int>? _readsDuringSync;
  final _pendingHistorySync = <String>{};
  final _conversationSyncChanges = StreamController<void>.broadcast();
  final _readPositions = StreamController<Map<String, int>>.broadcast();
  final _readDeliveries = <String, _ReadDelivery>{};
  bool _conversationsSynced = false;

  final _pendingMessages = <String, Map<String, PendingChatMessage>>{};
  final _pendingChanges = StreamController<String>.broadcast();
  final _phoneRequests = StreamController<ChatPhoneRequestEvent>.broadcast();
  final _appliedEvents = StreamController<ChatGatewayEvent>.broadcast(
    sync: true,
  );
  final Set<String> _activeTurnConversations = <String>{};
  final _turnMessageIds = <String, String?>{};
  final Set<String> _stoppingConversations = <String>{};
  final Map<String, _StreamingDraftBuffer> _streamingDrafts =
      <String, _StreamingDraftBuffer>{};
  int _nextDraftGeneration = 1;
  final Map<String, List<ActivityStep>> _liveActivitySteps =
      <String, List<ActivityStep>>{};

  /// By ID, oldest first. Several can wait in one chat, because background
  /// subagents ask for approvals next to each other and to the chat itself.
  final _openPrompts = <String, ChatActivePrompt>{};
  final Set<String> _respondingPromptIds = <String>{};
  List<SlashCommand> _commands = const [];
  final Map<String, Set<String>> _suppressedClarifyStepIds =
      <String, Set<String>>{};
  final Map<String, FailedTurnState> _failedTurns = <String, FailedTurnState>{};
  final Map<String, ConversationHistoryState> _historyStates =
      <String, ConversationHistoryState>{};
  final _inFlightHistoryOps = <String, _HistoryQueue>{};
  final StreamController<Set<String>> _activeTurnsController =
      StreamController<Set<String>>.broadcast();
  final StreamController<Set<String>> _stoppingTurnsController =
      StreamController<Set<String>>.broadcast();
  final StreamController<Map<String, StreamingDraft>>
  _streamingDraftsController =
      StreamController<Map<String, StreamingDraft>>.broadcast();
  final StreamController<Map<String, List<ActivityStep>>>
  _liveActivityStepsController =
      StreamController<Map<String, List<ActivityStep>>>.broadcast();
  final _openPromptsController =
      StreamController<Map<String, List<ChatActivePrompt>>>.broadcast();
  final StreamController<Set<String>> _respondingPromptIdsController =
      StreamController<Set<String>>.broadcast();
  final StreamController<List<SlashCommand>> _commandsController =
      StreamController<List<SlashCommand>>.broadcast();
  final StreamController<Map<String, FailedTurnState>> _failedTurnsController =
      StreamController<Map<String, FailedTurnState>>.broadcast();
  final StreamController<Map<String, ConversationHistoryState>>
  _historyStatesController =
      StreamController<Map<String, ConversationHistoryState>>.broadcast();
  final _notices = StreamController<Notice>.broadcast(sync: true);
  final _heldNotices = HeldNotices();
  final StreamController<ChatMessage> _recordedMessagesController =
      StreamController<ChatMessage>.broadcast();
  final StreamController<String> _deletedConversationsController =
      StreamController<String>.broadcast();
  final StreamController<ChatConnectionSnapshot> _connectionSnapshotController =
      StreamController<ChatConnectionSnapshot>.broadcast();
  StreamSubscription<ChatGatewayEvent>? _eventsSubscription;
  StreamSubscription<ChatGatewayConnectionState>? _connectionSubscription;
  ChatGatewayTarget? _activeTarget;
  ChatConnectionSnapshot _connectionSnapshot =
      const ChatConnectionSnapshot.initial();
  ChatTimerHandle? _reconnectTimer;
  int _reconnectAttempt = 0;
  Future<void>? _connectTask;
  StreamSubscription<ChatNetwork>? _networkSubscription;
  ChatNetwork _network = ChatNetwork.unknown;
  int _networkRevision = 0;
  bool _networkChangedDuringConnect = false;
  bool _foreground = true;
  bool _backgroundSuspended = false;
  ChatTimerHandle? _backgroundDisconnectTimer;
  Future<void>? _backgroundDisconnectFuture;
  String? _refusedDeviceId;
  ChatVersionMismatch? _versionMismatch;
  Future<void>? _pendingEventQueue;
  Future<void>? _backgroundSyncFuture;
  Future<void>? _outboxFlushFuture;
  ChatTimerHandle? _outboxRetryTimer;
  Completer<void> _outboxWake = Completer<void>();
  final _outboxSends = <String, _OutboxSend>{};
  bool _isOutboxHeld = false;
  int _connectionGeneration = 0;
  int _backgroundSyncGeneration = 0;
  int _liveMessageCount = 0;
  final _liveArrivals = <(String, int), int>{};
  final _liveMessagesBeforeFetch = Expando<int>();
  String? _openConversationId;
  bool _disposed = false;

  void setVisibility({
    required String? conversationId,
    required Set<String> previews,
    String? screenConversationId,
    bool canControlPhone = false,
    String? tellingConversationId,
  }) {
    _openConversationId = conversationId;
    _gatewayClient.setVisibility(
      conversationId: conversationId,
      previews: previews,
      screenConversationId: screenConversationId,
      canControlPhone: canControlPhone,
      tellingConversationId: tellingConversationId,
    );
    if (_disposed) return;
    _heldNotices.startFor(tellingConversationId).forEach(_notices.add);
  }

  /// What Hermes sent, in order, each once it has had its effect on the chats.
  /// Lost connections come in between as [ChatConnectionLostEvent].
  Stream<ChatGatewayEvent> get appliedEvents => _appliedEvents.stream;

  @override
  Stream<ChatPhoneRequestEvent> get phoneRequests => _phoneRequests.stream;

  @override
  Stream<void> get connectionLosses => _gatewayClient.connectionStates.where(
    (state) => state != ChatGatewayConnectionState.connected,
  );

  @override
  Future<bool> shareScreen(String requestId, SharedScreen screen) =>
      _gatewayClient.shareScreen(requestId, screen);

  @override
  Future<bool> refuseScreen(String requestId, ScreenCaptureFailure reason) =>
      _gatewayClient.refuseScreen(requestId, reason);

  @override
  Future<bool> reportPhoneAction(String requestId, PhoneActionResult result) =>
      _gatewayClient.reportPhoneAction(requestId, result);

  @override
  Future<bool> reportPhoneFailure(
    String requestId,
    PhoneControlFailure failure,
  ) => _gatewayClient.reportPhoneFailure(requestId, failure);

  Stream<List<InboxCard>> watchInbox() => _localStore.watchInbox();

  Future<int?> inboxReadThrough() => _localStore.inboxReadThrough();

  Future<void> markInboxRead(int throughId) async {
    await _localStore.markInboxRead(throughId);
    if (!_disposed) _readPositions.add({inboxConversationId: throughId});
    await _flushInboxRead();
  }

  Future<void> _flushInboxRead() async {
    if (!_isGatewayConnected) {
      return;
    }
    final generation = _connectionGeneration;
    final throughId = await _localStore.pendingInboxRead();
    if (throughId == null || generation != _connectionGeneration) {
      return;
    }
    try {
      await _gatewayClient.readInbox(throughId: throughId);
    } on ChatException {
      return;
    }
    if (generation == _connectionGeneration) {
      await _localStore.confirmInboxRead(throughId);
    }
  }

  Stream<List<Conversation>> watchConversations() => _conversations.watchAll();

  bool get conversationsSynced => _conversationsSynced;

  Stream<void> get conversationSyncChanges => _conversationSyncChanges.stream;

  Stream<Map<String, int>> get readPositions => _readPositions.stream;

  void _setConversationsSynced({required bool synced}) {
    if (_conversationsSynced == synced) return;
    _conversationsSynced = synced;
    _conversationSyncChanges.add(null);
  }

  Stream<Conversation?> watchConversation(String conversationId) =>
      _conversations.watchById(conversationId);

  int get historyPageSize => _historyPageSize;

  Stream<MessageWindow> watchMessages(
    String conversationId, {
    int atLeast = 0,
    ChatMessage? reachingBackTo,
  }) => _messages.watchByConversation(
    conversationId,
    limit: atLeast > _historyPageSize ? atLeast : _historyPageSize,
    reachingBackTo: reachingBackTo,
  );

  Future<List<ActivityStep>> loadActivitySteps(ChatMessage message) async =>
      message.steps ?? await _messages.listSteps(message.localId!);

  Stream<List<OutboxMessage>> watchOutbox(String conversationId) =>
      _outbox.watchByConversation(conversationId);

  Stream<String> get pendingChanges => _pendingChanges.stream;

  List<PendingChatMessage> pendingMessages(String conversationId) {
    final messages = _pendingMessages[conversationId];
    return messages == null ? const [] : List.unmodifiable(messages.values);
  }

  Future<List<OutgoingAttachment>> takeQueuedMessage(
    PendingChatMessage message,
  ) async {
    if (!_isGatewayConnected) {
      throw const ChatGatewayUnavailableException('Not connected to Hermes');
    }
    final files = <OutgoingAttachment>[];
    for (final file in message.attachments) {
      files.add(
        OutgoingAttachment(
          name: file.name,
          mimeType: file.mimeType,
          bytes: await downloadAttachment(file),
          inlineImage: file.inlineImage,
        ),
      );
    }
    if (!message.isQueued ||
        _pendingMessages[message.conversationId]?[message.clientMessageId] !=
            message ||
        !await _gatewayClient.cancelQueued(
          conversationId: message.conversationId,
          clientMessageId: message.clientMessageId,
        )) {
      throw const ChatConversationConflictException(
        'This message is no longer queued.',
      );
    }
    _removePending(message.conversationId, message.clientMessageId);
    return files;
  }

  void _removePending(String conversationId, String clientMessageId) {
    final messages = _pendingMessages[conversationId];
    if (messages == null || messages.remove(clientMessageId) == null) return;
    if (messages.isEmpty) _pendingMessages.remove(conversationId);
    _pendingChanges.add(conversationId);
  }

  Stream<Set<String>> watchActiveTurnConversations() =>
      _activeTurnsController.stream;

  Set<String> get activeTurnConversations =>
      Set<String>.unmodifiable(_activeTurnConversations);

  /// The message that Hermes' current turn answers. Null when Hermes started
  /// the turn on its own.
  String? turnMessageIdFor(String conversationId) =>
      _turnMessageIds[conversationId];

  Stream<Set<String>> watchStoppingConversations() =>
      _stoppingTurnsController.stream;

  Set<String> get stoppingConversations =>
      Set<String>.unmodifiable(_stoppingConversations);

  Stream<Map<String, StreamingDraft>> watchStreamingDrafts() =>
      _streamingDraftsController.stream;

  Map<String, StreamingDraft> get streamingDrafts =>
      Map<String, StreamingDraft>.unmodifiable({
        for (final entry in _streamingDrafts.entries)
          entry.key: entry.value.toDraft(),
      });

  bool hasVisibleStreamingDraft(String conversationId) =>
      _streamingDrafts[conversationId]?.hasNonWhitespace ?? false;

  int streamingDraftGeneration(String conversationId) =>
      _streamingDrafts[conversationId]?.generation ?? 0;

  Stream<Map<String, List<ActivityStep>>> watchLiveActivitySteps() =>
      _liveActivityStepsController.stream;

  Map<String, List<ActivityStep>> get liveActivitySteps =>
      Map<String, List<ActivityStep>>.unmodifiable(_liveActivitySteps);

  Stream<Map<String, List<ChatActivePrompt>>> watchOpenPrompts() =>
      _openPromptsController.stream;

  /// The prompts of each chat, oldest first.
  Map<String, List<ChatActivePrompt>> get openPrompts {
    final prompts = <String, List<ChatActivePrompt>>{};
    for (final prompt in _openPrompts.values) {
      (prompts[prompt.conversationId] ??= []).add(prompt);
    }
    return prompts;
  }

  List<ChatActivePrompt> openPromptsFor(String conversationId) => [
    for (final prompt in _openPrompts.values)
      if (prompt.conversationId == conversationId) prompt,
  ];

  Stream<Set<String>> watchRespondingPromptIds() =>
      _respondingPromptIdsController.stream;

  Set<String> get respondingPromptIds =>
      Set<String>.unmodifiable(_respondingPromptIds);

  Stream<List<SlashCommand>> watchCommands() => _commandsController.stream;

  List<SlashCommand> get commands => _commands;

  Stream<Map<String, FailedTurnState>> watchFailedTurns() =>
      _failedTurnsController.stream;

  Map<String, FailedTurnState> get failedTurns =>
      Map<String, FailedTurnState>.unmodifiable(_failedTurns);

  Stream<Map<String, ConversationHistoryState>> watchHistoryStates() =>
      _historyStatesController.stream;

  Map<String, ConversationHistoryState> get historyStates =>
      Map<String, ConversationHistoryState>.unmodifiable(_historyStates);

  Stream<Notice> watchNotices() => _notices.stream;

  Future<void> acknowledge(String eventId) =>
      _acknowledge(eventId, isSeen: true);

  /// For what the voice was to tell, so that no notice of it is needed.
  Future<void> acknowledgeTold(String eventId) {
    _heldNotices.remove(eventId);
    return _acknowledge(eventId, isSeen: true);
  }

  /// For what the voice was to tell, but the user hasn't heard.
  Future<void> leaveUnread(String eventId) {
    final sent = _acknowledge(eventId, isSeen: false);
    if (_heldNotices.remove(eventId) case final notice?) _notices.add(notice);
    return sent;
  }

  Future<void> _acknowledge(String eventId, {required bool isSeen}) async {
    try {
      await _gatewayClient.acknowledge(eventId: eventId, isSeen: isSeen);
    } on ChatException {
      return;
    }
  }

  void _notify(Notice notice) {
    if (!_heldNotices.hold(notice)) _notices.add(notice);
  }

  void _showRead(Map<String, int> positions) {
    _heldNotices.onRead(positions);
    if (!_disposed) _readPositions.add(positions);
  }

  Future<void> markRead(String conversationId, int messageId) async {
    final generation = _connectionGeneration;
    await _conversations.markRead(conversationId, lastReadMessageId: messageId);
    _showRead({conversationId: messageId});
    if (_isSyncGenerationCurrent(generation)) {
      await _sendRead(conversationId, messageId);
    }
  }

  Future<void> _sendRead(String conversationId, int throughId) async {
    final current = _readDeliveries[conversationId];
    if (current != null) {
      if (current.throughId > throughId ||
          (current.throughId == throughId && current.retry == null)) {
        return;
      }
      current.retry?.cancel();
    }
    final delivery = _readDeliveries[conversationId] = _ReadDelivery(throughId);
    await _deliverRead(conversationId, delivery);
  }

  Future<void> _deliverRead(String id, _ReadDelivery delivery) async {
    if (_readDeliveries[id] != delivery || !_isGatewayConnected) return;
    delivery.retry = null;
    try {
      await _gatewayClient.readConversation(
        conversationId: id,
        throughId: delivery.throughId,
      );
    } on ChatGatewayUnavailableException {
      if (_readDeliveries[id] != delivery || !_isGatewayConnected) return;
      final delay = _reconnectPolicy.delayForAttempt(
        ++delivery.attempts,
        foreground: _foreground,
      );
      delivery.retry = _delayScheduler.schedule(
        delay,
        () => unawaited(_deliverRead(id, delivery)),
      );
    } on ChatException {
      return;
    } finally {
      if (delivery.retry == null && _readDeliveries[id] == delivery) {
        _readDeliveries.remove(id);
      }
    }
  }

  Future<void> _flushReads(Map<String, int> reads, int generation) async {
    for (final read in reads.entries) {
      if (!_isSyncGenerationCurrent(generation)) return;
      await _sendRead(read.key, read.value);
    }
  }

  Stream<ChatMessage> watchRecordedMessages() =>
      _recordedMessagesController.stream;

  Stream<String> watchDeletedConversations() =>
      _deletedConversationsController.stream;

  Stream<ChatConnectionSnapshot> watchConnectionSnapshot() =>
      _connectionSnapshotController.stream;

  String? get refusedDeviceId => _refusedDeviceId;

  ChatVersionMismatch? get versionMismatch => _versionMismatch;

  ChatConnectionSnapshot get connectionSnapshot => _connectionSnapshot;

  Stream<ChatGatewayConnectionState> get connectionStates =>
      _gatewayClient.connectionStates;

  ChatGatewayConnectionState get connectionState =>
      _gatewayClient.connectionState;

  DateTime now() => _clock.now();

  Future<void> waitForBackgroundSync() async {
    final pending = _backgroundSyncFuture;
    if (pending != null) {
      await pending;
    }
  }

  Future<void> waitForSend(String conversationId) async {
    await _outboxSends[conversationId]?.done;
  }

  Future<void> waitForOutboxFlush() async {
    final pending = _outboxFlushFuture;
    if (pending != null) {
      await pending;
    }
  }

  Future<void> connect(ChatGatewayTarget target) async {
    if (_disposed) return;
    final replacing = _activeTarget != null;
    if (_activeTarget?.mailboxId != target.mailboxId) _suspendedPrompts.clear();
    _activeTarget = target;
    _backgroundSuspended = false;
    _cancelOutboxRetry();
    _cancelBackgroundDisconnectTimer();
    _cancelReconnectTimer();
    _reconnectAttempt = 0;
    _refusedDeviceId = null;
    _versionMismatch = null;
    final previous = _connectTask;
    if (previous != null) await previous;
    if (_isTargetStale(target)) return;
    _ensureEventsSubscribed();
    _networkSubscription ??= _connectivity.changes.listen(
      _networkChanged,
      onError: (Object _) => _networkChanged(ChatNetwork.unknown),
      onDone: () => _networkChanged(ChatNetwork.unknown),
    );
    await _attemptConnect(
      target,
      replacing ? _ConnectTrigger.replace : _ConnectTrigger.attach,
    );
  }

  void setForeground({required bool active, bool suspendConnection = false}) {
    if (!active) {
      _foreground = false;
      if (!suspendConnection) {
        _cancelBackgroundDisconnectTimer();
        return;
      }
      if (_disposed ||
          _activeTarget == null ||
          _backgroundSuspended ||
          _backgroundDisconnectTimer != null) {
        return;
      }
      _backgroundDisconnectTimer = _delayScheduler.schedule(
        _backgroundDisconnectDelay,
        () => unawaited(_suspendInBackground()),
      );
      return;
    }

    final wasForeground = _foreground;
    final wasSuspended = _backgroundSuspended;
    final hadDisconnectTimer = _backgroundDisconnectTimer != null;
    final disconnectInFlight = _backgroundDisconnectFuture;
    _foreground = true;
    _backgroundSuspended = false;
    _cancelBackgroundDisconnectTimer();
    if (wasSuspended || disconnectInFlight != null) {
      unawaited(_resumeFromBackground(disconnectInFlight));
      return;
    }
    if (wasForeground && !hadDisconnectTimer) return;
    final target = _activeTarget;
    if (target == null) return;
    if (_sessionReady) {
      unawaited(_refreshNetwork(target));
    } else {
      unawaited(reconnectNow());
    }
  }

  Future<void> _suspendInBackground() async {
    _backgroundDisconnectTimer = null;
    if (_disposed || _foreground || _activeTarget == null) {
      return;
    }
    _backgroundSuspended = true;
    _cancelReconnectTimer();
    _cancelOutboxRetry();
    _invalidateHistoryOperations();
    _clearAllLiveState(suspendPrompts: true);
    _clearAllHistoryStates();
    if (!_isGatewayConnected && _connectTask == null) {
      return;
    }
    final disconnect = _gatewayClient.disconnect();
    _backgroundDisconnectFuture = disconnect;
    try {
      await disconnect;
    } finally {
      if (identical(_backgroundDisconnectFuture, disconnect)) {
        _backgroundDisconnectFuture = null;
      }
    }
  }

  Future<void> _resumeFromBackground(Future<void>? disconnectInFlight) async {
    if (disconnectInFlight != null) await disconnectInFlight;
    if (_disposed || !_foreground || _backgroundSuspended) {
      return;
    }
    final target = _activeTarget;
    if (target == null) return;
    if (_sessionReady) {
      await _refreshNetwork(target);
      return;
    }
    await reconnectNow();
  }

  void _cancelBackgroundDisconnectTimer() {
    _backgroundDisconnectTimer?.cancel();
    _backgroundDisconnectTimer = null;
  }

  Future<void> reconnectNow() async {
    final target = _activeTarget;
    if (target == null ||
        _refusedDeviceId != null ||
        _sessionReady ||
        _connectTask != null) {
      return;
    }
    _cancelReconnectTimer();
    _reconnectAttempt = 0;
    await _attemptConnect(target, _ConnectTrigger.immediate);
  }

  Future<void> _refreshNetwork(ChatGatewayTarget target) async {
    final revision = ++_networkRevision;
    final network = await _connectivity.check();
    if (_isTargetStale(target) || revision != _networkRevision) return;
    _networkChanged(network);
  }

  void _networkChanged(ChatNetwork network) {
    _networkRevision++;
    final previous = _network;
    _network = network;
    final target = _activeTarget;
    if (target == null ||
        previous == network ||
        _refusedDeviceId != null ||
        _backgroundSuspended ||
        (network == ChatNetwork.unknown && previous != ChatNetwork.offline)) {
      return;
    }
    if (_sessionReady) {
      _gatewayClient.checkConnection();
      return;
    }
    if (_connectTask != null) {
      _networkChangedDuringConnect = true;
      return;
    }
    _scheduleRecovery(target, networkChanged: true);
  }

  void _pauseOffline() {
    _cancelReconnectTimer();
    _markUnreachable(
      reason: ChatUnreachableReason.relay,
      detail: 'No network connection',
    );
  }

  Future<void> syncConversations() async {
    final generation = _connectionGeneration;
    final updates = _inboxUpdatesDuringSync = <int>{};
    final promptUpdates = _promptUpdatesDuringSync = <String>{};
    final changed = _conversationUpdatesDuringSync = <String>{};
    final emojiUpdates = _emojiUpdatesDuringSync = <String>{};
    final reads = _readsDuringSync = <String, int>{};
    bool isCurrent() =>
        !_disposed &&
        generation == _connectionGeneration &&
        identical(_inboxUpdatesDuringSync, updates);
    try {
      final prompts = {..._suspendedPrompts, ..._openPrompts};
      final changes = await _syncPages(isCurrent, updates, prompts);
      if (changes == null || !isCurrent()) return;
      final result = await _localStore.reconcileSyncedConversations(
        changes.summaries,
        nextCursor: changes.cursor,
        deletedConversationIds: changes.deleted,
        updatedDuringSync: changed,
        emojiUpdatesDuringSync: emojiUpdates,
        readsDuringSync: reads,
      );
      if (!isCurrent()) return;
      for (final conversationId in result.deletedIds) {
        _clearConversationLiveState(conversationId, clearPrompts: true);
        _clearFailedTurn(conversationId);
        _clearConversationHistoryState(conversationId);
        _emitDeletedConversation(conversationId);
      }
      for (final id in promptUpdates) {
        prompts.remove(id);
        if (_openPrompts[id] case final live?) prompts[id] = live;
      }
      _suspendedPrompts.clear();
      _reconcileSyncedPrompts(prompts.values, deletedIds: result.deletedIds);
      _setConversationsSynced(synced: true);
      _heldNotices.onRead(result.readPositions);
      if (_readPositions.hasListener) {
        final through = await inboxReadThrough();
        if (!isCurrent()) return;
        _readPositions.add({
          ...result.readPositions,
          inboxConversationId: ?through,
        });
      }
      _readDeliveries.removeWhere((id, delivery) {
        if (result.pendingReads.containsKey(id) ||
            (result.readPositions[id] ?? 0) < delivery.throughId) {
          return false;
        }
        delivery.retry?.cancel();
        return true;
      });
      _scheduleBackgroundDeltaSync(result.history);
      unawaited(_flushReads(result.pendingReads, generation));
      await _flushInboxRead();
    } finally {
      if (identical(_inboxUpdatesDuringSync, updates)) {
        _inboxUpdatesDuringSync = null;
        _promptUpdatesDuringSync = null;
        _conversationUpdatesDuringSync = null;
        _emojiUpdatesDuringSync = null;
        _readsDuringSync = null;
      }
    }
  }

  Future<
    ({
      List<ChatConversationSummary> summaries,
      Set<String>? deleted,
      String? cursor,
    })?
  >
  _syncPages(
    bool Function() isCurrent,
    Set<int> updates,
    Map<String, ChatActivePrompt> prompts,
  ) async {
    final position = await _localStore.syncPosition();
    var revision = position.inboxRevision;
    final summaries = <ChatConversationSummary>[];
    final deleted = <String>{};
    int? continuation;
    while (isCurrent()) {
      final page = await _gatewayClient.sync(
        conversationCursor: position.conversationCursor,
        inboxRevision: revision,
        knownPromptIds: continuation == null ? prompts.keys.toList() : const [],
        continuation: continuation,
      );
      if (!isCurrent()) return null;
      final next = page.continuation;
      if (page.inboxRevision < revision ||
          (next != null && next <= (continuation ?? 0))) {
        throw const ChatGatewayUnavailableException('Invalid sync cursor');
      }
      summaries.addAll(page.conversations);
      deleted.addAll(page.deletedConversationIds);
      page.closedPromptIds.forEach(prompts.remove);
      for (final prompt in page.prompts) {
        prompts[prompt.promptId] = prompt;
      }
      if (page.inbox.isNotEmpty || page.inboxRevision != revision) {
        revision = page.inboxRevision;
        final cards = updates.isEmpty
            ? page.inbox
            : page.inbox
                  .where((card) => !updates.contains(card.cardId))
                  .toList(growable: false);
        await _localStore.applyInboxPage(cards, revision: revision);
      }
      if (next == null) {
        return (
          summaries: summaries,
          deleted: page.resetConversations ? null : deleted,
          cursor: page.conversationCursor,
        );
      }
      continuation = next;
    }
    return null;
  }

  /// Checks the newest page once per connection. Hermes sends every later
  /// change to it, whether or not the chat is on screen.
  Future<void> reconcileConversationOnOpen(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    if (_disposed || !_isGatewayConnected) return;
    final generation = _connectionGeneration;
    await _runSerializedHistoryOp(validatedId, () async {
      if (_hasVerifiedNewestPage(validatedId)) return;
      await _reconcileHistoryPage(validatedId, generation: generation);
    });
  }

  Future<void> loadOlderHistory(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    if (_disposed || !_isGatewayConnected) return;
    final current = _historyStates[validatedId];
    if (current != null && current.isLoadingOlder) {
      return;
    }
    final generation = _connectionGeneration;
    await _runSerializedHistoryOp(
      validatedId,
      () => _reconcileHistoryPage(
        validatedId,
        generation: generation,
        loadOlder: true,
      ),
    );
  }

  /// Everything Hermes recorded after [messageId]. What it sent before that has
  /// had its effect on the chats by then.
  Future<List<IncomingChatMessage>> fetchMessagesAfter(
    String conversationId,
    int messageId,
  ) async {
    final messages = <IncomingChatMessage>[];
    int? cursor = messageId;
    while (cursor != null) {
      final page = await _fetchPageAfter(conversationId, cursor);
      messages.addAll(page.messages);
      cursor = page.next;
    }
    await _pendingEventQueue;
    return messages;
  }

  Future<({List<IncomingChatMessage> messages, int? next})> _fetchPageAfter(
    String conversationId,
    int messageId,
  ) async {
    try {
      final page = await _gatewayClient.fetchHistory(
        conversationId: conversationId,
        afterId: messageId,
        limit: _historyPageSize,
      );
      final last = page.messages.lastOrNull?.serverMessageId;
      final hasMore = page.hasMore && last != null && last > messageId;
      return (messages: page.messages, next: hasMore ? last : null);
    } on ChatConversationNotFoundException {
      return (messages: const <IncomingChatMessage>[], next: null);
    }
  }

  Future<MessageWindow?> openWindowAround(
    String conversationId,
    int serverMessageId,
  ) {
    final generation = _connectionGeneration;
    return _runSerializedHistoryOp(conversationId, () async {
      try {
        final window = await _loadWindowAround(
          serverMessageId,
          _fetchedPages(conversationId, generation),
        );
        if (window == null) return null;
        return await _saveOnceNewest(conversationId, generation, window);
      } on ChatConversationNotFoundException {
        return null;
      } on ChatException {
        if (_isHistoryClosed(conversationId)) return null;
        return await _loadWindowAround(
          serverMessageId,
          _savedPages(conversationId),
        );
      }
    });
  }

  Future<MessageWindow> extendOlder(
    String conversationId,
    MessageWindow window,
  ) => _extendWindow(conversationId, window, isNewer: false);

  Future<MessageWindow> extendNewer(
    String conversationId,
    MessageWindow window,
  ) => _extendWindow(conversationId, window, isNewer: true);

  Future<MessageWindow> _extendWindow(
    String conversationId,
    MessageWindow window, {
    required bool isNewer,
  }) async {
    final validatedId = validateConversationId(conversationId);
    final generation = _connectionGeneration;
    final edge = isNewer ? window.messages.last : window.messages.first;
    Future<MessageWindow> extendFrom(_WindowPageLoader load) async {
      final page = await load(
        edge.serverMessageId!,
        isNewer: isNewer,
        limit: _historyPageSize,
      );
      final hadMore = isNewer ? window.hasNewer : window.hasOlder;
      return page.messages.isEmpty && page.hasMore == hadMore
          ? window
          : _attachPage(window, page, isNewer: isNewer);
    }

    final extended = await _runSerializedHistoryOp(validatedId, () async {
      try {
        return await _saveOnceNewest(
          validatedId,
          generation,
          await extendFrom(_fetchedPages(validatedId, generation)),
        );
      } on ChatConversationNotFoundException {
        return window;
      } on ChatException {
        if (window.fetched.isNotEmpty || _isHistoryClosed(validatedId)) {
          return window;
        }
        return await extendFrom(_savedPages(validatedId));
      }
    });
    return extended ?? window;
  }

  Future<MessageWindow?> _loadWindowAround(
    int serverMessageId,
    _WindowPageLoader load,
  ) async {
    final [older, newer] = await Future.wait([
      load(serverMessageId + 1, isNewer: false, limit: messageWindowSide),
      load(serverMessageId, isNewer: true, limit: messageWindowSide),
    ]);
    if (older.messages.lastOrNull?.serverMessageId != serverMessageId) {
      return null;
    }
    return _attachPage(
      _attachPage(const MessageWindow(), older, isNewer: false),
      newer,
      isNewer: true,
    );
  }

  _WindowPageLoader _fetchedPages(String conversationId, int generation) =>
      (cursor, {required isNewer, required limit}) async {
        _ensureHistoryLoadCurrent(conversationId, generation);
        final liveMessagesBefore = _liveMessageCount;
        final page = await _gatewayClient.fetchHistory(
          conversationId: conversationId,
          beforeId: isNewer ? null : cursor,
          afterId: isNewer ? cursor : null,
          limit: limit,
        );
        _ensureHistoryLoadCurrent(conversationId, generation);
        for (final message in page.messages) {
          _liveMessagesBeforeFetch[message] = liveMessagesBefore;
        }
        return (
          messages: [for (final message in page.messages) message.toMessage()],
          fetched: page.messages,
          hasMore: page.hasMore,
        );
      };

  _WindowPageLoader _savedPages(String conversationId) =>
      (cursor, {required isNewer, required limit}) async {
        final messages = await _messages.listPage(
          conversationId,
          beforeServerMessageId: isNewer ? null : cursor,
          afterServerMessageId: isNewer ? cursor : null,
          limit: isNewer ? limit + 1 : limit,
        );
        return (
          messages: messages.length > limit
              ? messages.sublist(0, limit)
              : messages,
          fetched: const <IncomingChatMessage>[],
          hasMore: !isNewer || messages.length > limit,
        );
      };

  Future<MessageWindow> _saveOnceNewest(
    String conversationId,
    int generation,
    MessageWindow window,
  ) async {
    if (window.hasNewer) return window;
    _ensureHistoryLoadCurrent(conversationId, generation);
    await _localStore.recordHistoryBatch([
      for (final message in window.fetched)
        if (!_arrivedLiveSinceFetch(message)) message,
    ]);
    _ensureHistoryLoadCurrent(conversationId, generation);
    _requireHistoryCheck(conversationId);
    if (window.fetched.length == window.messages.length) {
      _setConversationHistoryState(
        conversationId,
        ConversationHistoryState(
          oldestVerifiedServerMessageId: window.messages.first.serverMessageId,
          hasMoreOlder: window.hasOlder,
        ),
      );
    }
    return MessageWindow(messages: window.messages, hasOlder: window.hasOlder);
  }

  bool _arrivedLiveSinceFetch(IncomingChatMessage message) {
    final arrival =
        _liveArrivals[(message.conversationId, message.serverMessageId!)];
    return arrival != null && arrival > _liveMessagesBeforeFetch[message]!;
  }

  bool _isHistoryClosed(String conversationId) =>
      _disposed || _inFlightHistoryOps[conversationId]!.deleted;

  void _ensureHistoryLoadCurrent(String conversationId, int generation) {
    if (_isHistoryClosed(conversationId) ||
        !_isSyncGenerationCurrent(generation)) {
      throw const ChatGatewayUnavailableException('Not connected');
    }
  }

  Future<MessageSearchResult> searchMessages(String query) async {
    final page = await _searchHermes(query);
    if (page != null) return (matches: page.matches, reach: _reachOf(page));
    return (
      matches: await _messages.search(query),
      reach: MessageSearchReach.deviceOnly,
    );
  }

  Future<MessageSearchResult> searchOlderMessages(
    String query, {
    required List<MessageMatch> shown,
  }) async {
    final page = await _searchHermes(query, beforeId: shown.last.messageId);
    if (page == null) {
      return (matches: shown, reach: MessageSearchReach.interrupted);
    }
    return (matches: [...shown, ...page.matches], reach: _reachOf(page));
  }

  MessageSearchReach _reachOf(MessageMatchPage page) =>
      page.hasMore ? MessageSearchReach.hasMore : MessageSearchReach.everything;

  Future<MessageMatchPage?> _searchHermes(String query, {int? beforeId}) async {
    if (!_isGatewayConnected) return null;
    try {
      return await _gatewayClient.searchMessages(query, beforeId: beforeId);
    } on ChatException {
      return null;
    }
  }

  Future<ChatRenameReceipt> renameConversation({
    required String conversationId,
    required String rawTitle,
  }) async {
    final normalizedTitle = validateConversationTitle(rawTitle);
    final receipt = await _gatewayClient.renameConversation(
      conversationId: conversationId,
      title: normalizedTitle,
    );
    _conversationUpdatesDuringSync?.add(conversationId);
    await _conversations.updateTitle(conversationId, title: receipt.title);
    return receipt;
  }

  Future<bool> deleteConversation(String conversationId) async {
    final receipt = await _gatewayClient.deleteConversation(
      conversationId: conversationId,
    );
    _invalidateConversationHistory(conversationId);
    await _localStore.deleteConversation(conversationId);
    _clearConversationLiveState(conversationId, clearPrompts: true);
    _clearFailedTurn(conversationId);
    _clearConversationHistoryState(conversationId);
    _emitDeletedConversation(conversationId);
    return receipt.deleted;
  }

  Future<void> disconnect() async {
    _activeTarget = null;
    _versionMismatch = null;
    _backgroundSuspended = false;
    _cancelOutboxRetry();
    _cancelBackgroundDisconnectTimer();
    _cancelReconnectTimer();
    _reconnectAttempt = 0;
    _invalidateHistoryOperations();
    await _networkSubscription?.cancel();
    _networkSubscription = null;
    _network = ChatNetwork.unknown;
    await _eventsSubscription?.cancel();
    _eventsSubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    final pending = _pendingEventQueue;
    if (pending != null) {
      await pending;
    }
    _clearAllLiveState();
    _clearAllFailedTurns();
    _clearAllHistoryStates();
    _setConnectionSnapshot(const ChatConnectionSnapshot.initial());
    await _gatewayClient.disconnect();
  }

  Future<Uint8List> downloadAttachment(ChatAttachment attachment) =>
      _attachments.load(attachment);

  Future<OutboxMessage> enqueueNewConversation(
    String text, {
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlPhone = false,
  }) {
    return _enqueueMessage(
      conversationId: _idGenerator.nextConversationId(),
      text: text,
      inboxCardId: inboxCardId,
      attachments: attachments,
      canShowScreen: canShowScreen,
      canControlPhone: canControlPhone,
    );
  }

  Future<OutboxMessage> enqueueMessage({
    required String conversationId,
    required String rawText,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlPhone = false,
    bool fromLive = false,
    List<SpokenTurn> callContext = const [],
    List<SpokenLine> spokenLines = const [],
  }) {
    final validatedConversationId = validateConversationId(conversationId);
    final text = validateOutgoingMessageText(rawText, attachments: attachments);
    _clearFailedTurn(validatedConversationId);
    return _enqueueMessage(
      conversationId: validatedConversationId,
      text: text,
      attachments: attachments,
      canShowScreen: canShowScreen,
      canControlPhone: canControlPhone,
      fromLive: fromLive,
      callContext: callContext,
      spokenLines: spokenLines,
    );
  }

  /// Keeps what was said in a Live call after its last request. Without a
  /// connection it is lost.
  Future<void> addSpokenLines(
    String conversationId,
    List<SpokenLine> lines,
  ) async {
    await waitForSend(conversationId);
    try {
      await _gatewayClient.addSpokenLines(
        conversationId: conversationId,
        lines: lines,
      );
    } on ChatException {
      return;
    }
  }

  Future<void> flushOutbox({bool userInitiated = false}) {
    if (_disposed) {
      return Future<void>.value();
    }
    if (!_isGatewayConnected) {
      if (userInitiated) return reconnectNow();
      _scheduleReconnectIfNeeded();
      return Future<void>.value();
    }
    _cancelOutboxRetry();
    _isOutboxHeld = false;
    _wakeOutbox();
    return _outboxFlushFuture ??= _runOutboxFlushLoop();
  }

  Future<void> retryOutboxMessage(String clientMessageId) async {
    final validatedId = validateClientMessageId(clientMessageId);
    final existing = await _outbox.findByClientMessageId(validatedId);
    if (existing == null || existing.status != OutboxMessageStatus.failed) {
      return;
    }
    await _outbox.markPending(validatedId, updatedAt: _clock.now());
    if (_isGatewayConnected) {
      await flushOutbox();
      return;
    }
    unawaited(reconnectNow());
  }

  /// Keeps a message that isn't on its way yet from being sent, unless the user
  /// retries it. Returns false for any other.
  Future<bool> cancelUnsent(String clientMessageId, {required String reason}) =>
      _outbox.cancelPending(
        clientMessageId,
        errorMessage: reason,
        updatedAt: _clock.now(),
      );

  Future<OutboxMessage> retryFailedTurn(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    _clearFailedTurn(validatedId);
    final queued = await _enqueueMessage(
      conversationId: validatedId,
      text: retryTurnCommandText,
    );
    unawaited(flushOutbox(userInitiated: true));
    return queued;
  }

  Future<bool> stopTurn(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    if (!_stoppingConversations.add(validatedId)) {
      return true;
    }
    _emitStoppingConversations();
    try {
      final receipt = await _gatewayClient.stopTurn(
        conversationId: validatedId,
      );
      if (!receipt.stopped) {
        _clearConversationLiveState(validatedId);
      }
      return receipt.stopped;
    } finally {
      _stoppingConversations.remove(validatedId);
      _emitStoppingConversations();
    }
  }

  Future<ChatRespondReceipt?> respondToPrompt({
    required String promptId,
    required ChatPromptResponse response,
  }) async {
    final prompt = _openPrompts[promptId];
    if (prompt == null || !_respondingPromptIds.add(promptId)) {
      return null;
    }
    _emitRespondingPromptIds();
    try {
      final receipt = await _dispatchPromptResponse(prompt, response);
      if (receipt.accepted) {
        _recordAnsweredPromptStep(
          prompt: prompt,
          response: response,
          answeredAt: _clock.now().toUtc(),
        );
        _closePrompt(promptId);
      }
      return receipt;
    } on ChatConversationNotFoundException {
      _closePrompt(promptId);
      return null;
    } on ChatConversationConflictException {
      _closePrompt(promptId);
      return null;
    } finally {
      if (_respondingPromptIds.remove(promptId)) {
        _emitRespondingPromptIds();
      }
    }
  }

  Future<void> refreshCommands() async {
    if (_disposed) return;
    try {
      final fetched = await _gatewayClient.fetchCommands();
      if (_disposed) {
        return;
      }
      _setCommands(fetched);
    } on ChatException {
      return;
    }
  }

  Future<void> clearAllLocalData() async {
    _cancelOutboxRetry();
    _invalidateHistoryOperations();
    _clearAllLiveState();
    _clearAllFailedTurns();
    _clearAllHistoryStates();
    _setCommands(const []);
    await Future.wait([_attachments.clear(), _localStore.clearAll()]);
  }

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await disconnect();
    await _pendingChanges.close();
    await _phoneRequests.close();
    await _appliedEvents.close();
    await _activeTurnsController.close();
    await _stoppingTurnsController.close();
    await _streamingDraftsController.close();
    await _liveActivityStepsController.close();
    await _openPromptsController.close();
    await _respondingPromptIdsController.close();
    await _commandsController.close();
    await _failedTurnsController.close();
    await _historyStatesController.close();
    await _recordedMessagesController.close();
    await _notices.close();
    await _deletedConversationsController.close();
    await _conversationSyncChanges.close();
    await _readPositions.close();
    await _connectionSnapshotController.close();
  }

  bool get _isGatewayConnected =>
      _gatewayClient.connectionState == ChatGatewayConnectionState.connected;

  bool _isTargetStale(ChatGatewayTarget target) =>
      _disposed || !identical(_activeTarget, target);

  bool get _sessionReady =>
      _isGatewayConnected && _connectionSnapshot.isConnected;

  Future<void> _attemptConnect(
    ChatGatewayTarget target,
    _ConnectTrigger trigger,
  ) {
    return _connectTask ??= _runConnect(target, trigger).whenComplete(() {
      _connectTask = null;
      if (_isTargetStale(target) || _refusedDeviceId != null || _sessionReady) {
        return;
      }
      _scheduleRecovery(target, networkChanged: _networkChangedDuringConnect);
    });
  }

  Future<void> _runConnect(
    ChatGatewayTarget target,
    _ConnectTrigger trigger,
  ) async {
    if (trigger == _ConnectTrigger.replace) await _gatewayClient.disconnect();
    if (trigger == _ConnectTrigger.attach ||
        trigger == _ConnectTrigger.replace) {
      await _outbox.resetInFlightToPending(updatedAt: _clock.now());
    }
    if (trigger != _ConnectTrigger.automatic) await _refreshNetwork(target);
    if (_isTargetStale(target) ||
        _network == ChatNetwork.offline ||
        _sessionReady) {
      return;
    }
    _networkChangedDuringConnect = false;
    _setConnectionSnapshot(
      ChatConnectionSnapshot(
        state: ChatGatewayConnectionState.connecting,
        unreachableReason: _connectionSnapshot.unreachableReason,
        disconnectedSince: _connectionSnapshot.disconnectedSince,
        detail: _connectionSnapshot.detail,
      ),
    );
    try {
      final position = await _localStore.syncPosition();
      if (_isTargetStale(target)) return;
      await _gatewayClient.connect(target, syncFrom: position);
      if (_isTargetStale(target)) {
        return;
      }
      _cancelReconnectTimer();
      _showConnected();
      await _outbox.resetInFlightToPending(updatedAt: _clock.now());
      if (_isTargetStale(target) || !_isGatewayConnected) return;
      await _catchUp();
    } on ChatGatewayUnavailableException catch (error) {
      if (_isTargetStale(target)) {
        return;
      }
      if (error is ChatVersionMismatchException) {
        _versionMismatch = (
          deviceId: target.deviceId,
          mismatch: error.mismatch,
        );
      }
      _markUnreachable(reason: error.reason, detail: error.message);
    } on ChatUnauthorizedException catch (error) {
      if (_isTargetStale(target)) return;
      _refusedDeviceId = target.deviceId;
      _cancelReconnectTimer();
      _markUnreachable(
        reason: ChatUnreachableReason.hermes,
        detail: error.message,
      );
    } on ChatException catch (error) {
      if (_isTargetStale(target) || _isGatewayConnected) {
        return;
      }
      _markUnreachable(
        reason: ChatUnreachableReason.hermes,
        detail: error.message,
      );
    }
  }

  Future<void> _catchUp() async {
    final flushed = flushOutbox();
    try {
      await syncConversations();
      if (_isGatewayConnected) _reconnectAttempt = 0;
    } finally {
      if (_isGatewayConnected) unawaited(refreshCommands());
      await flushed;
    }
  }

  bool get _canSendOutbox =>
      !_disposed && _isGatewayConnected && !_isOutboxHeld;

  void _wakeOutbox() {
    if (!_outboxWake.isCompleted) _outboxWake.complete();
  }

  Future<void> _runOutboxFlushLoop() async {
    try {
      while (true) {
        final wake = _outboxWake = Completer<void>();
        await _startOutboxSends();
        if (_outboxSends.isEmpty && !wake.isCompleted) return;
        await wake.future;
      }
    } finally {
      _outboxFlushFuture = null;
    }
  }

  Future<void> _startOutboxSends() async {
    if (!_canSendOutbox) return;
    final messages = await _outbox.listNextPending(
      busyConversations: _outboxSends.keys.toSet(),
      canUpload: !_outboxSends.values.any((send) => send.isUpload),
    );
    if (!_canSendOutbox) return;
    messages.forEach(_startOutboxSend);
  }

  void _startOutboxSend(OutboxMessage message) {
    final done = dispatchOutboxMessage(message).whenComplete(() {
      _outboxSends.remove(message.conversationId);
      _wakeOutbox();
    });
    _outboxSends[message.conversationId] = (
      done: done,
      isUpload: message.attachments.isNotEmpty,
    );
  }

  Future<void> dispatchOutboxMessage(OutboxMessage message) async {
    final isWaiting = await _outbox.markSending(
      message.clientMessageId,
      updatedAt: _clock.now(),
    );
    if (!isWaiting) return;
    try {
      final receipt = await _gatewayClient.sendMessage(
        conversationId: message.conversationId,
        clientMessageId: message.clientMessageId,
        text: message.text,
        inboxCardId: message.inboxCardId,
        attachments: message.attachments,
        canShowScreen: message.canShowScreen,
        canControlPhone: message.canControlPhone,
        fromLive: message.fromLive,
        callContext: message.callContext,
        spokenLines: message.spokenLines,
        resumeUpload: message.attemptCount > 0,
      );
      if (receipt.pending) {
        await _outbox.remove(message.clientMessageId);
        return;
      }
      if (!receipt.deduplicated) return;
      if (receipt.attachments.length != message.attachments.length) {
        throw const ChatSendRejectedException(
          'Hermes could not confirm all attachments.',
        );
      }
      await _localStore.recordServerMessage(
        IncomingChatMessage(
          conversationId: message.conversationId,
          clientMessageId: message.clientMessageId,
          role: ChatMessageRole.user,
          content: message.text,
          spokenLines: message.spokenLines,
          attachments: receipt.attachments,
          createdAt: message.createdAt,
        ),
      );
      _requireHistoryCheck(message.conversationId);
    } on ChatSendRejectedException catch (error) {
      await _outbox.markFailed(
        message.clientMessageId,
        errorMessage: error.message,
        updatedAt: _clock.now(),
      );
    } on ChatUnauthorizedException catch (error) {
      await _outbox.markFailed(
        message.clientMessageId,
        errorMessage: error.message,
        updatedAt: _clock.now(),
      );
    } on ChatGatewayUnavailableException catch (error) {
      _isOutboxHeld = true;
      await _outbox.markPending(
        message.clientMessageId,
        updatedAt: _clock.now(),
      );
      if (_isGatewayConnected) {
        _scheduleOutboxRetry(message.attemptCount + 1);
      } else if (_connectTask == null && _activeTarget != null) {
        _markUnreachable(reason: error.reason, detail: error.message);
        _scheduleReconnectIfNeeded();
      }
    }
  }

  void _scheduleOutboxRetry(int attempt) {
    if (_activeTarget == null ||
        _backgroundSuspended ||
        _refusedDeviceId != null) {
      return;
    }
    _cancelOutboxRetry();
    final delay = _reconnectPolicy.delayForAttempt(
      attempt,
      foreground: _foreground,
    );
    late final ChatTimerHandle timer;
    timer = _delayScheduler.schedule(delay, () {
      if (!identical(timer, _outboxRetryTimer)) return;
      _outboxRetryTimer = null;
      if (_isGatewayConnected) unawaited(flushOutbox());
    });
    _outboxRetryTimer = timer;
  }

  void _cancelOutboxRetry() {
    _outboxRetryTimer?.cancel();
    _outboxRetryTimer = null;
  }

  void _scheduleBackgroundDeltaSync(List<HistorySync> summaries) {
    final backgroundGeneration = ++_backgroundSyncGeneration;
    _pendingHistorySync
      ..clear()
      ..addAll(summaries.map((item) => item.conversationId));
    if (summaries.isEmpty) return;
    final connectionGeneration = _connectionGeneration;
    late final Future<void> runFuture;
    runFuture =
        _runBackgroundDeltaSync(
          summaries,
          connectionGeneration: connectionGeneration,
          backgroundGeneration: backgroundGeneration,
        ).whenComplete(() {
          if (identical(_backgroundSyncFuture, runFuture)) {
            _pendingHistorySync.clear();
            _backgroundSyncFuture = null;
          }
        });
    _backgroundSyncFuture = runFuture;
    unawaited(runFuture);
  }

  Future<void> _runBackgroundDeltaSync(
    List<HistorySync> summaries, {
    required int connectionGeneration,
    required int backgroundGeneration,
  }) async {
    final remaining = summaries.iterator;
    var stopped = false;
    Future<void> syncRemaining() async {
      while (!stopped &&
          _isBackgroundSyncCurrent(
            connectionGeneration,
            backgroundGeneration,
          ) &&
          remaining.moveNext()) {
        try {
          await _syncSingleSummaryInBackground(
            remaining.current,
            connectionGeneration: connectionGeneration,
            backgroundGeneration: backgroundGeneration,
          );
        } on ChatGatewayUnavailableException {
          stopped = true;
        } on ChatUnauthorizedException {
          stopped = true;
        } on ChatException {
          continue;
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < maxConcurrentHistorySyncs; i++) syncRemaining(),
    ]);
  }

  Future<void> _syncSingleSummaryInBackground(
    HistorySync summary, {
    required int connectionGeneration,
    required int backgroundGeneration,
  }) async {
    final conversationId = summary.conversationId;
    final serverLatestId = summary.serverId;
    bool isCurrent() =>
        _isBackgroundSyncCurrent(connectionGeneration, backgroundGeneration) &&
        _pendingHistorySync.contains(conversationId);

    if (serverLatestId == null || serverLatestId <= summary.cachedId) {
      await _runSerializedHistoryOp(conversationId, () async {
        if (!isCurrent() || _hasVerifiedNewestPage(conversationId)) return;
        await _reconcileHistoryPage(
          conversationId,
          generation: connectionGeneration,
          backgroundGeneration: backgroundGeneration,
        );
      });
      return;
    }
    int? cursor = summary.cachedId;
    while (cursor != null) {
      final afterId = cursor;
      cursor = await _runSerializedHistoryOp(
        conversationId,
        () => _syncDeltaPage(conversationId, afterId, isCurrent),
      );
    }
  }

  Future<int?> _syncDeltaPage(
    String conversationId,
    int afterId,
    bool Function() isCurrent,
  ) async {
    if (!isCurrent()) return null;
    final page = await _gatewayClient.fetchHistory(
      conversationId: conversationId,
      afterId: afterId,
      limit: _historyPageSize,
    );
    if (!isCurrent() || page.messages.isEmpty) return null;
    await _recordHistoryExceptLive(conversationId, page.messages);
    final nextCursor = page.messages.last.serverMessageId;
    return page.hasMore && nextCursor != null && nextCursor > afterId
        ? nextCursor
        : null;
  }

  Future<void> _recordHistoryExceptLive(
    String conversationId,
    List<IncomingChatMessage> messages,
  ) {
    final liveIds = _inFlightHistoryOps[conversationId]!.liveIds;
    return _localStore.recordHistoryBatch(
      liveIds.isEmpty
          ? messages
          : [
              for (final message in messages)
                if (!liveIds.contains(message.serverMessageId)) message,
            ],
    );
  }

  Future<void> _reconcileHistoryPage(
    String conversationId, {
    required int generation,
    int? backgroundGeneration,
    bool loadOlder = false,
  }) async {
    if (!_isSyncGenerationCurrent(generation)) return;
    final queue = _inFlightHistoryOps[conversationId]!;
    int? beforeId;
    if (loadOlder) {
      beforeId = await _resolveOlderPageCursor(conversationId);
      if (!_isSyncGenerationCurrent(generation)) return;
    }
    final saved = await _messages.describePage(
      conversationId,
      beforeServerMessageId: beforeId,
      limit: _historyPageSize,
    );
    if (queue.deleted || !_isSyncGenerationCurrent(generation)) return;
    if (beforeId != null) {
      final current = _historyStateOf(conversationId);
      if (!current.hasMoreOlder && saved == null) return;
      _setConversationHistoryState(
        conversationId,
        current.copyWith(isLoadingOlder: true),
      );
    }
    try {
      final page = await _fetchHistoryPageOrNull(
        conversationId: conversationId,
        beforeId: beforeId,
        limit: _historyPageSize,
        fingerprint: saved?.fingerprint,
      );
      if (page == null ||
          !_isSyncGenerationCurrent(generation) ||
          queue.deleted ||
          (backgroundGeneration != null &&
              backgroundGeneration != _backgroundSyncGeneration)) {
        return;
      }

      if (!page.unchanged) {
        await _localStore.reconcileHistoryPage(
          conversationId: conversationId,
          beforeServerMessageId: beforeId,
          messages: page.messages,
          hasMore: page.hasMore,
          liveServerIds: queue.liveIds,
        );
        if (queue.deleted || !_isSyncGenerationCurrent(generation)) return;
      }
      final current = _historyStateOf(conversationId);
      final savedId = saved?.oldestServerMessageId;
      final verifiedId = page.unchanged
          ? savedId
          : page.messages.firstOrNull?.serverMessageId;
      final hasVerifiedNewestPage =
          !queue.missedChange && (!loadOlder || current.hasVerifiedNewestPage);
      final keepsOlderPages =
          !loadOlder &&
          current.oldestVerifiedServerMessageId != null &&
          verifiedId == savedId;
      _setConversationHistoryState(
        conversationId,
        keepsOlderPages
            ? current.copyWith(hasVerifiedNewestPage: hasVerifiedNewestPage)
            : ConversationHistoryState(
                oldestVerifiedServerMessageId: verifiedId ?? beforeId,
                hasMoreOlder: page.hasMore,
                hasVerifiedNewestPage: hasVerifiedNewestPage,
              ),
      );
    } finally {
      if (beforeId != null) {
        _clearLoadingOlderFlag(conversationId, generation: generation);
      }
    }
  }

  Future<ChatHistoryPage?> _fetchHistoryPageOrNull({
    required String conversationId,
    required String? fingerprint,
    required int limit,
    int? beforeId,
  }) async {
    try {
      return await _gatewayClient.fetchHistory(
        conversationId: conversationId,
        beforeId: beforeId,
        limit: limit,
        fingerprint: fingerprint,
      );
    } on ChatConversationNotFoundException {
      return null;
    } on ChatGatewayUnavailableException {
      return null;
    } on ChatUnauthorizedException {
      return null;
    }
  }

  Future<int?> _resolveOlderPageCursor(String conversationId) async {
    final oldestVerifiedId = _historyStateOf(conversationId)
        .oldestVerifiedServerMessageId;
    if (oldestVerifiedId != null) return oldestVerifiedId;
    final newestCached = await _messages.listPage(
      conversationId,
      limit: _historyPageSize,
    );
    return newestCached.firstOrNull?.serverMessageId;
  }

  void _clearLoadingOlderFlag(
    String conversationId, {
    required int generation,
  }) {
    if (!_isSyncGenerationCurrent(generation)) {
      return;
    }
    final existing = _historyStates[conversationId];
    if (existing == null || !existing.isLoadingOlder) {
      return;
    }
    _setConversationHistoryState(
      conversationId,
      existing.copyWith(isLoadingOlder: false),
    );
  }

  Future<T?> _runSerializedHistoryOp<T>(
    String conversationId,
    Future<T?> Function() action,
  ) async {
    final queue = _inFlightHistoryOps[conversationId] ??= _HistoryQueue();
    final previous = queue.tail;
    final gate = queue.tail = Completer<void>();
    if (previous != null) {
      await previous.future;
    }
    try {
      if (queue.deleted) return null;
      queue.liveIds.clear();
      queue.missedChange = false;
      return await action();
    } finally {
      if (identical(queue.tail, gate)) {
        _inFlightHistoryOps.remove(conversationId);
      }
      gate.complete();
    }
  }

  void _invalidateConversationHistory(String id) {
    _conversationUpdatesDuringSync?.add(id);
    _pendingHistorySync.remove(id);
    _inFlightHistoryOps[id]?.deleted = true;
  }

  void _invalidateHistoryOperations() {
    for (final delivery in _readDeliveries.values) {
      delivery.retry?.cancel();
    }
    _readDeliveries.clear();
    _setConversationsSynced(synced: false);
    _connectionGeneration += 1;
    _backgroundSyncGeneration += 1;
  }

  bool _isSyncGenerationCurrent(int generation) {
    return !_disposed &&
        _connectionGeneration == generation &&
        _isGatewayConnected;
  }

  bool _isBackgroundSyncCurrent(
    int connectionGeneration,
    int backgroundGeneration,
  ) {
    return _isSyncGenerationCurrent(connectionGeneration) &&
        _backgroundSyncGeneration == backgroundGeneration;
  }

  Future<OutboxMessage> _enqueueMessage({
    required String conversationId,
    required String text,
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlPhone = false,
    bool fromLive = false,
    List<SpokenTurn> callContext = const [],
    List<SpokenLine> spokenLines = const [],
  }) async {
    final timestamp = _clock.now().toUtc();
    final outboxMessage = OutboxMessage(
      inboxCardId: inboxCardId,
      clientMessageId: _idGenerator.nextClientMessageId(),
      conversationId: conversationId,
      attachments: attachments,
      canShowScreen: canShowScreen,
      canControlPhone: canControlPhone,
      fromLive: fromLive,
      callContext: callContext,
      spokenLines: spokenLines,
      text: text,
      createdAt: timestamp,
      updatedAt: timestamp,
    );
    if (inboxCardId == null &&
        _activeTurnConversations.contains(conversationId)) {
      await _outbox.enqueue(outboxMessage);
      return outboxMessage;
    }
    await _localStore.enqueueLocalMessage(
      outboxMessage: outboxMessage,
      conversationCreatedAt: timestamp,
    );
    if (inboxCardId != null) {
      _setConversationHistoryState(
        conversationId,
        const ConversationHistoryState(hasMoreOlder: false),
      );
    }
    return outboxMessage;
  }

  void _ensureEventsSubscribed() {
    _eventsSubscription ??= _gatewayClient.events.listen(_enqueueEvent);
    _connectionSubscription ??= _gatewayClient.connectionStates.listen(
      _handleConnectionStateChanged,
    );
  }

  void _handleConnectionStateChanged(ChatGatewayConnectionState state) {
    if (state == ChatGatewayConnectionState.connected) {
      if (_connectTask != null) return;
      _refusedDeviceId = null;
      _reconnectAttempt = 0;
      _cancelReconnectTimer();
      _showConnected();
      unawaited(_flushAfterExternalReconnect());
      return;
    }
    if (state != ChatGatewayConnectionState.disconnected) {
      return;
    }
    _enqueueEvent(const ChatConnectionLostEvent());
    _cancelOutboxRetry();
    final wasConnected = _connectionSnapshot.isConnected;
    _invalidateHistoryOperations();
    _clearAllLiveState(suspendPrompts: _activeTarget != null);
    _clearAllHistoryStates();
    final target = _activeTarget;
    if (target == null ||
        !wasConnected ||
        _refusedDeviceId != null ||
        _backgroundSuspended) {
      return;
    }
    unawaited(_outbox.resetInFlightToPending(updatedAt: _clock.now()));
    _markUnreachable(reason: ChatUnreachableReason.hermes);
    if (_connectTask != null) return;
    if (_network == ChatNetwork.offline) {
      _pauseOffline();
      return;
    }
    _scheduleReconnect(target, delay: Duration.zero);
  }

  Future<void> _flushAfterExternalReconnect() async {
    await _outbox.resetInFlightToPending(updatedAt: _clock.now());
    try {
      await _catchUp();
    } on ChatException {
      return;
    }
  }

  void _markUnreachable({
    required ChatUnreachableReason reason,
    String? detail,
  }) {
    _setConnectionSnapshot(
      ChatConnectionSnapshot(
        state: ChatGatewayConnectionState.disconnected,
        unreachableReason: reason,
        disconnectedSince:
            _connectionSnapshot.disconnectedSince ?? _clock.now().toUtc(),
        detail: detail,
      ),
    );
  }

  void _scheduleReconnectIfNeeded() {
    final target = _activeTarget;
    if (target == null ||
        _refusedDeviceId != null ||
        _connectTask != null ||
        _reconnectTimer != null) {
      return;
    }
    _scheduleRecovery(target);
  }

  void _scheduleRecovery(
    ChatGatewayTarget target, {
    bool networkChanged = false,
  }) {
    if (_backgroundSuspended) {
      return;
    }
    if (_network == ChatNetwork.offline) {
      _pauseOffline();
      return;
    }
    final delay = networkChanged
        ? networkChangeDelay
        : _reconnectPolicy.delayForAttempt(
            ++_reconnectAttempt,
            foreground: _foreground,
          );
    _scheduleReconnect(target, delay: delay);
  }

  void _scheduleReconnect(ChatGatewayTarget target, {required Duration delay}) {
    _cancelReconnectTimer();
    late final ChatTimerHandle timer;
    timer = _delayScheduler.schedule(delay, () {
      if (!identical(timer, _reconnectTimer)) return;
      _reconnectTimer = null;
      unawaited(_attemptConnect(target, _ConnectTrigger.automatic));
    });
    _reconnectTimer = timer;
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _showConnected() {
    _versionMismatch = null;
    _setConnectionSnapshot(
      ChatConnectionSnapshot.connected(
        canStartLive: _gatewayClient.canStartLive,
      ),
    );
  }

  void _setConnectionSnapshot(ChatConnectionSnapshot next) {
    if (_connectionSnapshot == next) {
      return;
    }
    _connectionSnapshot = next;
    if (!_connectionSnapshotController.isClosed) {
      _connectionSnapshotController.add(next);
    }
  }

  void _enqueueEvent(ChatGatewayEvent event) {
    final previous = _pendingEventQueue ?? Future<void>.value();
    late final Future<void> current;
    current = previous.then((_) => _applyEvent(event)).whenComplete(() {
      if (identical(_pendingEventQueue, current)) {
        _pendingEventQueue = null;
      }
    });
    _pendingEventQueue = current;
  }

  Future<void> _applyEvent(ChatGatewayEvent event) async {
    try {
      await _handleGatewayEvent(event);
    } on Object {
      [
        ..._inFlightHistoryOps.keys,
        ..._historyStates.keys,
      ].forEach(_requireHistoryCheck);
      rethrow;
    }
    if (!_appliedEvents.isClosed) _appliedEvents.add(event);
  }

  Future<void> _handleGatewayEvent(ChatGatewayEvent event) async {
    final notice = Notice.fromEvent(event);
    if (notice != null && notice.isTransient) {
      final thread = await _conversations.findById(notice.conversationId);
      final latest = thread?.latestMessageId ?? 0;
      final read = thread?.lastReadMessageId ?? 0;
      _notify(notice.afterMessage(latest > read ? latest : read));
    } else if (notice != null) {
      _notify(notice);
    }
    switch (event) {
      case ChatPendingMessageEvent(:final message, :final removed):
        final conversationId = message.conversationId;
        final clientId = message.clientMessageId;
        if (removed) {
          _removePending(conversationId, clientId);
          return;
        }
        (_pendingMessages[conversationId] ??= {})[clientId] = message;
        _pendingChanges.add(conversationId);
        await _outbox.remove(clientId);
      case ChatConversationReadEvent(:final conversationId, :final throughId):
        final delivery = _readDeliveries[conversationId];
        if (delivery != null && delivery.throughId <= throughId) {
          _readDeliveries.remove(conversationId)?.retry?.cancel();
        }
        final reads = _readsDuringSync;
        if (reads != null && throughId > (reads[conversationId] ?? 0)) {
          reads[conversationId] = throughId;
        }
        await _conversations.markRead(
          conversationId,
          lastReadMessageId: throughId,
        );
        _showRead({conversationId: throughId});
      case ChatInboxEvent(:final card):
        _inboxUpdatesDuringSync?.add(card.cardId);
        await _localStore.upsertInboxCards([card]);
        if (card.isRead && _readPositions.hasListener) {
          final through = await inboxReadThrough();
          if (!_disposed && through != null) {
            _readPositions.add({inboxConversationId: through});
          }
        }
      case ChatIncomingMessageEvent(:final message):
        _conversationUpdatesDuringSync?.add(message.conversationId);
        if (message.serverMessageId case final id?) {
          _inFlightHistoryOps[message.conversationId]?.liveIds.add(id);
          _liveArrivals[(message.conversationId, id)] = ++_liveMessageCount;
        }
        final liveSteps = message.role == ChatMessageRole.assistant
            ? _liveActivitySteps[message.conversationId]
            : null;
        final messageToRecord = message.steps == null && liveSteps != null
            ? message.withSteps(liveSteps)
            : message;
        final stored = await _localStore.recordServerMessage(messageToRecord);
        if (!_recordedMessagesController.isClosed) {
          _recordedMessagesController.add(stored);
        }
        if (message.clientMessageId case final id?) {
          _removePending(message.conversationId, id);
        }
        for (final id in message.mergedClientMessageIds) {
          _removePending(message.conversationId, id);
        }
        if (message.role == ChatMessageRole.assistant ||
            message.steps != null) {
          _clearStreamingDraft(message.conversationId);
          _clearLiveActivitySteps(message.conversationId);
        }
      case ChatSpokenLinesEvent():
        await _localStore.applySpokenLines(event);
      case ChatTurnEvent():
        _handleTurnEvent(event);
      case ChatDeltaEvent(
        :final conversationId,
        :final delta,
        :final timestamp,
        :final reset,
      ):
        _applyDelta(
          conversationId: conversationId,
          delta: delta,
          timestamp: timestamp,
          reset: reset,
        );
      case ChatStepEvent(:final conversationId, :final step):
        _applyActivityStep(conversationId: conversationId, step: step);
      case ChatStepDeltaEvent(
        :final conversationId,
        :final stepId,
        :final delta,
      ):
        _appendActivityStepText(
          conversationId: conversationId,
          stepId: stepId,
          delta: delta,
        );
      case ChatConversationEvent():
        if (event.action == ChatConversationAction.deleted) {
          _invalidateConversationHistory(event.conversationId);
        } else if (event.isEmojiOnly) {
          _emojiUpdatesDuringSync?.add(event.conversationId);
        } else {
          _conversationUpdatesDuringSync?.add(event.conversationId);
        }
        await _localStore.applyConversationEvent(event);
        if (event.action == ChatConversationAction.deleted) {
          _clearConversationLiveState(event.conversationId, clearPrompts: true);
          _clearFailedTurn(event.conversationId);
          _clearConversationHistoryState(event.conversationId);
          _emitDeletedConversation(event.conversationId);
        }
      case ChatPromptEvent(:final prompt):
        _openPrompt(prompt);
      case ChatPromptClosedEvent(:final promptId):
        _closePrompt(promptId);
      case ChatPhoneRequestEvent():
        if (!_disposed && _isGatewayConnected) _phoneRequests.add(event);
      case ChatConnectionLostEvent():
        break;
    }
  }

  void _handleTurnEvent(ChatTurnEvent event) {
    final conversationId = event.conversationId;
    if (event.status == ChatTurnStatus.started) {
      final isOther = _turnMessageIds[conversationId] != event.clientMessageId;
      _turnMessageIds[conversationId] = event.clientMessageId;
      final added = _activeTurnConversations.add(conversationId);
      _clearStreamingDraft(conversationId);
      _clearLiveActivitySteps(conversationId);
      _clearFailedTurn(conversationId);
      if (added || isOther) {
        _emitActiveTurns();
      }
      return;
    }
    _clearConversationLiveState(conversationId);
    if (event.status == ChatTurnStatus.failed) {
      _setFailedTurn(
        FailedTurnState(
          conversationId: conversationId,
          failedAt: event.timestamp,
          clientMessageId: event.clientMessageId,
          error: event.error,
        ),
      );
      return;
    }
    _clearFailedTurn(conversationId);
  }

  void _applyDelta({
    required String conversationId,
    required String delta,
    required DateTime timestamp,
    required bool reset,
  }) {
    if (!_activeTurnConversations.contains(conversationId)) {
      return;
    }
    if (delta.isEmpty) {
      if (reset) {
        _clearStreamingDraft(conversationId);
      }
      return;
    }
    final existing = _streamingDrafts[conversationId];
    // While a chat isn't open, Hermes only sends the beginning of its reply.
    if (reset &&
        existing != null &&
        conversationId != _openConversationId &&
        isPreviewOf(delta, existing.toDraft().text)) {
      return;
    }
    if (existing != null && !reset) {
      existing.append(delta, timestamp);
    } else {
      _streamingDrafts[conversationId] = _StreamingDraftBuffer(
        conversationId: conversationId,
        initialText: delta,
        updatedAt: timestamp,
        generation: _nextDraftGeneration++,
      );
    }
    _emitStreamingDrafts();
  }

  void _setConversationHistoryState(
    String conversationId,
    ConversationHistoryState next,
  ) {
    if (_historyStates[conversationId] == next) {
      return;
    }
    _historyStates[conversationId] = next;
    _emitHistoryStates();
  }

  ConversationHistoryState _historyStateOf(String conversationId) =>
      _historyStates[conversationId] ?? const ConversationHistoryState();

  bool _hasVerifiedNewestPage(String conversationId) =>
      _historyStateOf(conversationId).hasVerifiedNewestPage;

  void _requireHistoryCheck(String conversationId) {
    _inFlightHistoryOps[conversationId]?.missedChange = true;
    final state = _historyStates[conversationId];
    if (state == null) return;
    _setConversationHistoryState(
      conversationId,
      state.copyWith(hasVerifiedNewestPage: false),
    );
  }

  void _clearConversationHistoryState(String conversationId) {
    if (_historyStates.remove(conversationId) != null) {
      _emitHistoryStates();
    }
  }

  void _clearAllHistoryStates() {
    if (_historyStates.isNotEmpty) {
      _historyStates.clear();
      _emitHistoryStates();
    }
  }

  void _applyActivityStep({
    required String conversationId,
    required ActivityStep step,
  }) {
    if (!_activeTurnConversations.contains(conversationId)) {
      return;
    }
    if (_suppressedClarifyStepIds[conversationId]?.contains(step.stepId) ??
        false) {
      return;
    }
    _upsertLiveStep(conversationId, step, mergeExisting: true);
  }

  void _appendActivityStepText({
    required String conversationId,
    required String stepId,
    required String delta,
  }) {
    final steps = _liveActivitySteps[conversationId];
    final index =
        steps?.indexWhere((candidate) => candidate.stepId == stepId) ?? -1;
    if (steps == null || index < 0) {
      return;
    }
    final previous = steps[index];
    _upsertLiveStep(
      conversationId,
      ActivityStep(
        stepId: previous.stepId,
        kind: previous.kind,
        status: previous.status,
        timestamp: previous.timestamp,
        text: '${previous.text ?? ''}$delta',
      ),
      mergeExisting: true,
      baseSteps: steps,
    );
  }

  void _upsertLiveStep(
    String conversationId,
    ActivityStep step, {
    required bool mergeExisting,
    List<ActivityStep>? baseSteps,
  }) {
    final nextSteps = List<ActivityStep>.of(
      baseSteps ?? _liveActivitySteps[conversationId] ?? const <ActivityStep>[],
    );
    final existingIndex = nextSteps.indexWhere(
      (candidate) => candidate.stepId == step.stepId,
    );
    if (existingIndex >= 0) {
      final previous = nextSteps[existingIndex];
      nextSteps[existingIndex] = mergeExisting
          ? ActivityStep(
              stepId: step.stepId,
              kind: step.kind,
              status: step.status,
              timestamp: step.timestamp,
              durationMs: step.durationMs ?? previous.durationMs,
              text: step.text ?? previous.text,
              toolName: step.toolName ?? previous.toolName,
              arguments: step.arguments ?? previous.arguments,
              result: step.result ?? previous.result,
              error: step.error ?? previous.error,
            )
          : step;
    } else {
      nextSteps.add(step);
    }
    _liveActivitySteps[conversationId] = List<ActivityStep>.unmodifiable(
      nextSteps,
    );
    _emitLiveActivitySteps();
  }

  void _clearConversationLiveState(
    String conversationId, {
    bool clearPrompts = false,
  }) {
    _turnMessageIds.remove(conversationId);
    if (_activeTurnConversations.remove(conversationId)) {
      _emitActiveTurns();
    }
    _clearStreamingDraft(conversationId);
    _clearLiveActivitySteps(conversationId);
    _suppressedClarifyStepIds.remove(conversationId);
    for (final prompt in {..._suspendedPrompts, ..._openPrompts}.values) {
      if (prompt.conversationId == conversationId &&
          (clearPrompts || prompt.kind == ChatPromptKind.question)) {
        _closePrompt(prompt.promptId);
      }
    }
  }

  void _setFailedTurn(FailedTurnState next) {
    if (_failedTurns[next.conversationId] == next) {
      return;
    }
    _failedTurns[next.conversationId] = next;
    _emitFailedTurns();
  }

  void _clearFailedTurn(String conversationId) {
    if (_failedTurns.remove(conversationId) != null) {
      _emitFailedTurns();
    }
  }

  void _clearAllFailedTurns() {
    if (_failedTurns.isNotEmpty) {
      _failedTurns.clear();
      _emitFailedTurns();
    }
  }

  void _clearStreamingDraft(String conversationId) {
    if (_streamingDrafts.remove(conversationId) != null) {
      _emitStreamingDrafts();
    }
  }

  void _clearLiveActivitySteps(String conversationId) {
    if (_liveActivitySteps.remove(conversationId) != null) {
      _emitLiveActivitySteps();
    }
  }

  void _clearAllLiveState({bool suspendPrompts = false}) {
    if (suspendPrompts) {
      _suspendedPrompts.addAll(_openPrompts);
    } else {
      _suspendedPrompts.clear();
    }
    _pendingMessages.keys.forEach(_pendingChanges.add);
    _pendingMessages.clear();
    _turnMessageIds.clear();
    if (_activeTurnConversations.isNotEmpty) {
      _activeTurnConversations.clear();
      _emitActiveTurns();
    }
    if (_streamingDrafts.isNotEmpty) {
      _streamingDrafts.clear();
      _emitStreamingDrafts();
    }
    if (_liveActivitySteps.isNotEmpty) {
      _liveActivitySteps.clear();
      _emitLiveActivitySteps();
    }
    _suppressedClarifyStepIds.clear();
    if (_openPrompts.isNotEmpty) {
      _openPrompts.clear();
      _emitOpenPrompts();
    }
    if (_respondingPromptIds.isNotEmpty) {
      _respondingPromptIds.clear();
      _emitRespondingPromptIds();
    }
  }

  Future<ChatRespondReceipt> _dispatchPromptResponse(
    ChatActivePrompt prompt,
    ChatPromptResponse response,
  ) {
    return switch (response) {
      ChatSingleChoiceResponse(:final choice) => _gatewayClient.respondToPrompt(
        promptId: prompt.promptId,
        conversationId: prompt.conversationId,
        choice: choice,
      ),
      ChatMultiChoiceResponse(:final choices) => _gatewayClient.respondToPrompt(
        promptId: prompt.promptId,
        conversationId: prompt.conversationId,
        choices: choices,
      ),
      ChatFreeTextResponse(:final text) => _gatewayClient.respondToPrompt(
        promptId: prompt.promptId,
        conversationId: prompt.conversationId,
        text: text.trim(),
      ),
      ChatSkipQuestionResponse() => _gatewayClient.respondToPrompt(
        promptId: prompt.promptId,
        conversationId: prompt.conversationId,
        skip: true,
      ),
      ChatApprovalDecisionResponse(:final choice) =>
        _gatewayClient.respondToPrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          choice: choice,
        ),
      ChatModelSelectionResponse(:final provider, :final modelId) =>
        _gatewayClient.respondToPrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          provider: provider,
          choice: modelId,
        ),
      ChatChoiceSelectionResponse(:final value) =>
        _gatewayClient.respondToPrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          choice: value,
        ),
      ChatSlashConfirmDecisionResponse(:final choice) =>
        _gatewayClient.respondToPrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          choice: choice,
        ),
      ChatCancelPromptResponse() => _gatewayClient.respondToPrompt(
        promptId: prompt.promptId,
        conversationId: prompt.conversationId,
        cancel: true,
      ),
    };
  }

  void _reconcileSyncedPrompts(
    Iterable<ChatActivePrompt> prompts, {
    required Set<String> deletedIds,
  }) {
    final next = [
      for (final prompt in prompts)
        if (!deletedIds.contains(prompt.conversationId)) prompt,
    ];
    var turnsChanged = false;
    for (final prompt in next) {
      if (_bindPromptToTurn(prompt)) turnsChanged = true;
    }
    if (turnsChanged) {
      _emitActiveTurns();
    }
    if (listsEqual(_openPrompts.values.toList(), next)) {
      return;
    }
    _openPrompts
      ..clear()
      ..addEntries([
        for (final prompt in next) MapEntry(prompt.promptId, prompt),
      ]);
    _emitOpenPrompts();
  }

  bool _bindPromptToTurn(ChatActivePrompt prompt) {
    if (prompt.kind != ChatPromptKind.question) {
      return false;
    }
    _clearFailedTurn(prompt.conversationId);
    return _activeTurnConversations.add(prompt.conversationId);
  }

  void _openPrompt(ChatActivePrompt prompt) {
    _promptUpdatesDuringSync?.add(prompt.promptId);
    if (_bindPromptToTurn(prompt)) {
      _emitActiveTurns();
    }
    if (_openPrompts[prompt.promptId] == prompt) {
      return;
    }
    _openPrompts[prompt.promptId] = prompt;
    _emitOpenPrompts();
  }

  void _closePrompt(String promptId) {
    _promptUpdatesDuringSync?.add(promptId);
    _suspendedPrompts.remove(promptId);
    _heldNotices.onPromptClosed(promptId);
    if (_openPrompts.remove(promptId) != null) _emitOpenPrompts();
  }

  void _recordAnsweredPromptStep({
    required ChatActivePrompt prompt,
    required ChatPromptResponse response,
    required DateTime answeredAt,
  }) {
    final step = _buildAnsweredPromptStep(
      prompt: prompt,
      response: response,
      answeredAt: answeredAt,
    );
    if (step == null) {
      return;
    }
    final conversationId = prompt.conversationId;
    if (!_activeTurnConversations.contains(conversationId)) return;
    final baseSteps = prompt.kind == ChatPromptKind.question
        ? _suppressRunningClarifySteps(conversationId)
        : null;
    _upsertLiveStep(
      conversationId,
      step,
      mergeExisting: false,
      baseSteps: baseSteps,
    );
  }

  List<ActivityStep> _suppressRunningClarifySteps(String conversationId) {
    final existing =
        _liveActivitySteps[conversationId] ?? const <ActivityStep>[];
    final retained = <ActivityStep>[];
    for (final candidate in existing) {
      if (_isRunningRawClarifyStep(candidate)) {
        _suppressedClarifyStepIds
            .putIfAbsent(conversationId, () => <String>{})
            .add(candidate.stepId);
        continue;
      }
      retained.add(candidate);
    }
    return retained;
  }

  ActivityStep? _buildAnsweredPromptStep({
    required ChatActivePrompt prompt,
    required ChatPromptResponse response,
    required DateTime answeredAt,
  }) {
    final elapsedMs = answeredAt.difference(prompt.timestamp).inMilliseconds;
    final durationMs = elapsedMs < 0 ? 0 : elapsedMs;

    return switch (prompt.kind) {
      ChatPromptKind.question => _buildAnsweredQuestionStep(
        prompt: prompt,
        response: response,
        durationMs: durationMs,
      ),
      ChatPromptKind.approval => _buildAnsweredApprovalStep(
        prompt: prompt,
        response: response,
        durationMs: durationMs,
      ),
      ChatPromptKind.modelPicker ||
      ChatPromptKind.choicePicker ||
      ChatPromptKind.slashConfirm => null,
    };
  }

  ActivityStep? _buildAnsweredQuestionStep({
    required ChatActivePrompt prompt,
    required ChatPromptResponse response,
    required int durationMs,
  }) {
    final question = prompt.question;
    if (question == null) {
      return null;
    }
    final answerResult = switch (response) {
      ChatSingleChoiceResponse(:final choice) => <String, Object?>{
        stepFieldAnswer: choice,
      },
      ChatMultiChoiceResponse(:final choices) => <String, Object?>{
        stepFieldAnswer: choices.join(', '),
        stepFieldChoices: choices,
      },
      ChatFreeTextResponse(:final text) => <String, Object?>{
        stepFieldAnswer: text.trim(),
      },
      ChatSkipQuestionResponse() => <String, Object?>{
        stepFieldAnswer: skippedPromptAnswerLabel,
        stepFieldSkipped: true,
      },
      ChatApprovalDecisionResponse() ||
      ChatModelSelectionResponse() ||
      ChatChoiceSelectionResponse() ||
      ChatSlashConfirmDecisionResponse() ||
      ChatCancelPromptResponse() => null,
    };
    if (answerResult == null) {
      return null;
    }
    return ActivityStep(
      stepId: prompt.promptId,
      kind: ActivityStepKind.tool,
      status: ActivityStepStatus.completed,
      timestamp: prompt.timestamp,
      durationMs: durationMs,
      toolName: clarifyToolName,
      arguments: jsonEncode(<String, Object?>{
        stepFieldQuestion: question.question,
      }),
      result: jsonEncode(answerResult),
    );
  }

  ActivityStep? _buildAnsweredApprovalStep({
    required ChatActivePrompt prompt,
    required ChatPromptResponse response,
    required int durationMs,
  }) {
    final approval = prompt.approval;
    if (approval == null || response is! ChatApprovalDecisionResponse) {
      return null;
    }
    final trimmedReason = approval.reason?.trim();
    final arguments = <String, Object?>{
      stepFieldCommand: approval.command,
      if (trimmedReason != null && trimmedReason.isNotEmpty)
        stepFieldReason: trimmedReason,
    };
    return ActivityStep(
      stepId: prompt.promptId,
      kind: ActivityStepKind.tool,
      status: ActivityStepStatus.completed,
      timestamp: prompt.timestamp,
      durationMs: durationMs,
      toolName: approvalToolName,
      arguments: jsonEncode(arguments),
      result: jsonEncode(<String, Object?>{
        stepFieldDecision: response.label,
        stepFieldChoice: response.choice,
      }),
    );
  }

  void _updateAwaitingReply() => _gatewayClient.setAwaitingReply(
    awaiting: _activeTurnConversations.any(
      (conversation) => openPromptsFor(conversation).isEmpty,
    ),
  );

  void _emitActiveTurns() {
    _updateAwaitingReply();
    if (!_activeTurnsController.isClosed) {
      _activeTurnsController.add(activeTurnConversations);
    }
  }

  void _emitStoppingConversations() {
    if (!_stoppingTurnsController.isClosed) {
      _stoppingTurnsController.add(stoppingConversations);
    }
  }

  void _emitStreamingDrafts() {
    if (!_streamingDraftsController.isClosed) {
      _streamingDraftsController.add(streamingDrafts);
    }
  }

  void _emitLiveActivitySteps() {
    if (!_liveActivityStepsController.isClosed) {
      _liveActivityStepsController.add(liveActivitySteps);
    }
  }

  void _emitOpenPrompts() {
    _updateAwaitingReply();
    if (!_openPromptsController.isClosed) {
      _openPromptsController.add(openPrompts);
    }
  }

  void _emitRespondingPromptIds() {
    if (!_respondingPromptIdsController.isClosed) {
      _respondingPromptIdsController.add(respondingPromptIds);
    }
  }

  void _setCommands(List<SlashCommand> next) {
    final immutable = List<SlashCommand>.unmodifiable(next);
    if (listsEqual(_commands, immutable)) {
      return;
    }
    _commands = immutable;
    if (!_commandsController.isClosed) {
      _commandsController.add(_commands);
    }
  }

  void _emitFailedTurns() {
    if (!_failedTurnsController.isClosed) {
      _failedTurnsController.add(failedTurns);
    }
  }

  void _emitHistoryStates() {
    if (!_historyStatesController.isClosed) {
      _historyStatesController.add(historyStates);
    }
  }

  void _emitDeletedConversation(String conversationId) {
    _heldNotices.onDeleted(conversationId);
    _readDeliveries.remove(conversationId)?.retry?.cancel();
    _invalidateConversationHistory(conversationId);
    if (_pendingMessages.remove(conversationId) != null) {
      _pendingChanges.add(conversationId);
    }
    if (!_deletedConversationsController.isClosed) {
      _deletedConversationsController.add(conversationId);
    }
  }
}

MessageWindow _attachPage(
  MessageWindow window,
  _WindowPage page, {
  required bool isNewer,
}) => MessageWindow(
  messages: isNewer
      ? [...window.messages, ...page.messages]
      : [...page.messages, ...window.messages],
  fetched: isNewer
      ? [...window.fetched, ...page.fetched]
      : [...page.fetched, ...window.fetched],
  hasOlder: isNewer ? window.hasOlder : page.hasMore,
  hasNewer: isNewer ? page.hasMore : window.hasNewer,
);

bool _isRunningRawClarifyStep(ActivityStep step) {
  return step.kind == ActivityStepKind.tool &&
      step.status == ActivityStepStatus.running &&
      step.toolName?.trim().toLowerCase() == clarifyToolName &&
      !step.stepId.startsWith(clarifyPromptIdPrefix);
}
