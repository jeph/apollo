import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/chat/domain/approval_wording.dart';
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
import 'package:apollo/shared/collections/list_equality.dart';

typedef ChatVersionMismatch = ({String deviceId, ProtocolMismatch mismatch});

enum _ConnectTrigger { attach, replace, immediate, automatic }

final class _ReadDelivery(final int throughId) {
  int attempts = 0;
  Timer? retry;
}

final class _HistoryQueue() {
  Completer<void>? tail;
  final liveIds = <int>{};
  bool missedChange = false;
  bool deleted = false;
}

final class _ChangesDuringSync() {
  final cardIds = <int>{};
  final promptIds = <String>{};
  final conversationIds = <String>{};
  final emojiConversationIds = <String>{};
  final reads = <String, int>{};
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

typedef _AnsweredPrompt = ({
  String toolName,
  Map<String, Object?> arguments,
  Map<String, Object?> result,
});

typedef _StreamingDraft = ({String text, int generation});

final class _PerChat<T extends Object>() {
  final _values = <String, T>{};
  final _changes = StreamController<Map<String, T>>.broadcast();

  Stream<Map<String, T>> get changes => _changes.stream;

  Map<String, T> get all => Map.unmodifiable(_values);

  T? operator [](String conversationId) => _values[conversationId];

  void operator []=(String conversationId, T value) {
    if (_values[conversationId] == value) return;
    _values[conversationId] = value;
    _changes.add(all);
  }

  void remove(String conversationId) {
    if (_values.remove(conversationId) != null) _changes.add(all);
  }

  void clear() {
    if (_values.isEmpty) return;
    _values.clear();
    _changes.add(all);
  }
}

final class ChatService({
  required final ConversationRepository _conversations,
  required final MessageRepository _messages,
  required final OutboxRepository _outbox,
  required final ChatLocalStore _localStore,
  required final ChatGatewayClient _gatewayClient,
  required final AttachmentCache _attachments,
  required final ChatIdGenerator _idGenerator,
  required final DateTime Function() _now,
  required final Timer Function(Duration, void Function()) _startTimer,
  required final ChatConnectivity _connectivity,
  final BackgroundSending? _backgroundSending,
  final ChatReconnectPolicy _reconnectPolicy = const ChatReconnectPolicy(),
  final int _historyPageSize = defaultMessagePageSize,
}) implements DeviceRequests {
  _ChangesDuringSync? _duringSync;
  final _suspendedPrompts = <String, ChatActivePrompt>{};
  final _pendingHistorySync = <String>{};
  final _conversationSyncChanges = StreamController<void>.broadcast();
  final _readPositions = StreamController<Map<String, int>>.broadcast();
  final _readDeliveries = <String, _ReadDelivery>{};
  bool _conversationsSynced = false;

  final _pendingMessages = <String, Map<String, PendingChatMessage>>{};
  final _pendingChanges = StreamController<String>.broadcast();
  final _deviceRequests = StreamController<ChatDeviceRequestEvent>.broadcast();
  final _appliedEvents = StreamController<ChatGatewayEvent>.broadcast(
    sync: true,
  );
  final Set<String> _activeTurnConversations = <String>{};
  final _turnMessageIds = <String, String?>{};
  final Set<String> _stoppingConversations = <String>{};
  final _streamingDrafts = _PerChat<_StreamingDraft>();
  int _nextDraftGeneration = 1;
  final _liveActivitySteps = _PerChat<List<ActivityStep>>();

  /// By ID, oldest first. Several can wait in one chat, because background
  /// subagents ask for approvals next to each other and to the chat itself.
  final _openPrompts = <String, ChatActivePrompt>{};
  final Set<String> _respondingPromptIds = <String>{};
  List<SlashCommand> _commands = const [];
  final Map<String, Set<String>> _suppressedClarifyStepIds =
      <String, Set<String>>{};
  final _failedTurns = _PerChat<FailedTurnState>();
  final _historyStates = _PerChat<ConversationHistoryState>();
  final _inFlightHistoryOps = <String, _HistoryQueue>{};
  final StreamController<Set<String>> _activeTurnsController =
      StreamController<Set<String>>.broadcast();
  final StreamController<Set<String>> _stoppingTurnsController =
      StreamController<Set<String>>.broadcast();
  final _openPromptsController =
      StreamController<Map<String, List<ChatActivePrompt>>>.broadcast();
  final StreamController<Set<String>> _respondingPromptIdsController =
      StreamController<Set<String>>.broadcast();
  final StreamController<List<SlashCommand>> _commandsController =
      StreamController<List<SlashCommand>>.broadcast();
  final _notices = StreamController<Notice>.broadcast(sync: true);
  final _seenNotices = StreamController<String>.broadcast(sync: true);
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
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  Future<void>? _connectTask;
  StreamSubscription<ChatNetwork>? _networkSubscription;
  ChatNetwork _network = ChatNetwork.unknown;
  int _networkRevision = 0;
  bool _networkChangedDuringConnect = false;
  bool _foreground = true;
  bool _backgroundSuspended = false;
  Timer? _backgroundDisconnectTimer;
  Future<void>? _backgroundDisconnectFuture;
  bool _isConnectedForSends = false;
  StreamSubscription<bool>? _unsentSubscription;
  bool _hasUnsent = false;
  bool _isSendingInBackground = false;
  String? _refusedDeviceId;
  ChatVersionMismatch? _versionMismatch;
  Future<void>? _pendingEventQueue;
  Future<void>? _backgroundSyncFuture;
  Future<void>? _outboxFlushFuture;
  Timer? _outboxRetryTimer;
  Completer<void> _outboxWake = Completer<void>();
  final _outboxSends = <String, _OutboxSend>{};
  bool _isOutboxHeld = false;
  int _connectionGeneration = 0;
  int _backgroundSyncGeneration = 0;
  int _liveMessageCount = 0;
  final _liveArrivals = <(String, int), int>{};
  final _liveMessagesBeforeFetch = Expando<int>();
  Set<String> _openConversationIds = const {};

  void setVisibility(VisibleChats visible) {
    _openConversationIds = visible.conversationIds;
    _gatewayClient.setVisibility(visible);
    _heldNotices.startFor(visible.tellingConversationId).forEach(_notices.add);
  }

  /// What Hermes sent, in order, each once it has had its effect on the chats.
  /// Lost connections come in between as [ChatConnectionLostEvent].
  Stream<ChatGatewayEvent> get appliedEvents => _appliedEvents.stream;

  @override
  Stream<ChatDeviceRequestEvent> get deviceRequests => _deviceRequests.stream;

  @override
  Stream<void> get connectionLosses => _gatewayClient.connectionStates.where(
    (state) => state != ChatGatewayConnectionState.connected,
  );

  @override
  DeviceAnswers get deviceAnswers => _gatewayClient;

  Stream<List<InboxCard>> watchInbox() => _localStore.watchInbox();

  Future<int?> inboxReadThrough() => _localStore.inboxReadThrough();

  Future<void> markInboxRead(int throughId) async {
    await _localStore.markInboxRead(throughId);
    _readPositions.add({inboxConversationId: throughId});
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

  /// The reply so far in each chat that Hermes is writing in.
  Stream<Map<String, String>> watchStreamingDrafts() =>
      _streamingDrafts.changes.map(_draftTexts);

  Map<String, String> get streamingDrafts => _draftTexts(_streamingDrafts.all);

  bool hasVisibleStreamingDraft(String conversationId) =>
      _streamingDrafts[conversationId]?.text.trimLeft().isNotEmpty ?? false;

  int streamingDraftGeneration(String conversationId) =>
      _streamingDrafts[conversationId]?.generation ?? 0;

  Stream<Map<String, List<ActivityStep>>> watchLiveActivitySteps() =>
      _liveActivitySteps.changes;

  Map<String, List<ActivityStep>> get liveActivitySteps =>
      _liveActivitySteps.all;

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
      _failedTurns.changes;

  Map<String, FailedTurnState> get failedTurns => _failedTurns.all;

  Stream<Map<String, ConversationHistoryState>> watchHistoryStates() =>
      _historyStates.changes;

  Map<String, ConversationHistoryState> get historyStates => _historyStates.all;

  Stream<Notice> watchNotices() => _notices.stream;

  /// A screen saw this event before Hermes sent the push. Only a device that
  /// sends its own system notifications needs the same cancellation.
  Stream<String> get seenNotices => _seenNotices.stream;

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
    _readPositions.add(positions);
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
      delivery.retry = _startTimer(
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

  /// Whether Hermes can be asked right now. The [connectionSnapshot] doesn't
  /// tell while Apollo has let the connection go in the background.
  bool get isConnected =>
      !_backgroundSuspended &&
      _isGatewayConnected &&
      _connectionSnapshot.isConnected;

  Stream<ChatGatewayConnectionState> get connectionStates =>
      _gatewayClient.connectionStates;

  ChatGatewayConnectionState get connectionState =>
      _gatewayClient.connectionState;

  DateTime now() => _now();

  Future<void> waitForBackgroundSync() async {
    await _backgroundSyncFuture;
  }

  Future<void> waitForSend(String conversationId) async {
    await _outboxSends[conversationId]?.done;
  }

  Future<void> waitForOutboxFlush() async {
    await _outboxFlushFuture;
  }

  Future<void> connect(ChatGatewayTarget target) async {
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
    _unsentSubscription ??= _outbox.watchHasUnsent().listen(_unsentChanged);
    _updateBackgroundSending();
    await _attemptConnect(
      target,
      replacing ? _ConnectTrigger.replace : _ConnectTrigger.attach,
    );
  }

  void setForeground({required bool active, bool suspendConnection = false}) {
    if (!active) {
      _foreground = false;
      _updateBackgroundSending();
      if (!suspendConnection) {
        _cancelBackgroundDisconnectTimer();
        return;
      }
      if (_activeTarget == null ||
          _backgroundSuspended ||
          _backgroundDisconnectTimer != null) {
        return;
      }
      _backgroundDisconnectTimer = _startTimer(
        defaultBackgroundDisconnectDelay,
        () => _hasUnsent
            ? _stayConnectedForSends()
            : unawaited(_suspendInBackground()),
      );
      return;
    }

    final wasForeground = _foreground;
    final disconnectInFlight = _backgroundDisconnectFuture;
    _foreground = true;
    _backgroundSuspended = false;
    _updateBackgroundSending();
    _cancelBackgroundDisconnectTimer();
    if (!wasForeground || disconnectInFlight != null) {
      unawaited(_resumeFromBackground(disconnectInFlight));
    }
  }

  /// A send that makes no progress loses its connection, so one that is still
  /// running at the next check is worth waiting for.
  void _stayConnectedForSends() {
    _isConnectedForSends = true;
    _backgroundDisconnectTimer = _startTimer(
      backgroundSendCheckInterval,
      () => _outboxSends.isEmpty
          ? unawaited(_suspendInBackground())
          : _stayConnectedForSends(),
    );
  }

  void _unsentChanged(bool hasUnsent) {
    _hasUnsent = hasUnsent;
    _updateBackgroundSending();
    if (!hasUnsent && _isConnectedForSends) unawaited(_suspendInBackground());
  }

  void _updateBackgroundSending() {
    final isNeeded =
        _hasUnsent &&
        !_foreground &&
        !_backgroundSuspended &&
        _activeTarget != null &&
        _refusedDeviceId == null;
    if (_isSendingInBackground == isNeeded) return;
    _isSendingInBackground = isNeeded;
    unawaited(
      isNeeded ? _backgroundSending?.start() : _backgroundSending?.stop(),
    );
  }

  Future<void> _suspendInBackground() async {
    _cancelBackgroundDisconnectTimer();
    if (_foreground || _activeTarget == null) {
      return;
    }
    _backgroundSuspended = true;
    _updateBackgroundSending();
    _cancelReconnectTimer();
    _cancelOutboxRetry();
    _invalidateHistoryOperations();
    _clearAllLiveState(suspendPrompts: true);
    _historyStates.clear();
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
    if (!_foreground || _backgroundSuspended) {
      return;
    }
    final target = _activeTarget;
    if (target == null) return;
    if (isConnected) {
      await _refreshNetwork(target);
      return;
    }
    await reconnectNow();
  }

  void _cancelBackgroundDisconnectTimer() {
    _backgroundDisconnectTimer?.cancel();
    _backgroundDisconnectTimer = null;
    _isConnectedForSends = false;
  }

  Future<void> reconnectNow() async {
    if (_backgroundDisconnectFuture case final disconnect?) await disconnect;
    _backgroundSuspended = false;
    final target = _activeTarget;
    if (target == null ||
        _refusedDeviceId != null ||
        isConnected ||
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
    if (isConnected) {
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
    final live = _duringSync = _ChangesDuringSync();
    bool isCurrent() =>
        generation == _connectionGeneration && identical(_duringSync, live);
    try {
      final prompts = {..._suspendedPrompts, ..._openPrompts};
      final changes = await _syncPages(isCurrent, live.cardIds, prompts);
      if (changes == null || !isCurrent()) return;
      final result = await _localStore.reconcileSyncedConversations(
        changes.summaries,
        nextCursor: changes.cursor,
        deletedConversationIds: changes.deleted,
        updatedDuringSync: live.conversationIds,
        emojiUpdatesDuringSync: live.emojiConversationIds,
        readsDuringSync: live.reads,
      );
      if (!isCurrent()) return;
      result.deletedIds.forEach(_emitDeletedConversation);
      for (final id in live.promptIds) {
        prompts.remove(id);
        if (_openPrompts[id] case final prompt?) prompts[id] = prompt;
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
      if (identical(_duringSync, live)) _duringSync = null;
    }
  }

  Future<({List<Conversation> summaries, Set<String>? deleted, String cursor})?>
  _syncPages(
    bool Function() isCurrent,
    Set<int> updates,
    Map<String, ChatActivePrompt> prompts,
  ) async {
    final position = await _localStore.syncPosition();
    var revision = position.inboxRevision;
    final summaries = <Conversation>[];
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
    if (!_isGatewayConnected) return;
    final generation = _connectionGeneration;
    await _runSerializedHistoryOp(conversationId, () async {
      if (_hasVerifiedNewestPage(conversationId)) return;
      await _reconcileHistoryPage(conversationId, generation: generation);
    });
  }

  Future<void> loadOlderHistory(String conversationId) async {
    if (!_isGatewayConnected) return;
    final current = _historyStates[conversationId];
    if (current != null && current.isLoadingOlder) {
      return;
    }
    final generation = _connectionGeneration;
    await _runSerializedHistoryOp(
      conversationId,
      () => _reconcileHistoryPage(
        conversationId,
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
      try {
        final page = await _gatewayClient.fetchHistory(
          conversationId: conversationId,
          afterId: cursor,
          limit: _historyPageSize,
        );
        messages.addAll(page.messages);
        cursor = _cursorAfter(page, cursor);
      } on ChatConversationNotFoundException {
        cursor = null;
      }
    }
    await _pendingEventQueue;
    return messages;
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
        if (_isHistoryDeleted(conversationId)) return null;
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

    final extended = await _runSerializedHistoryOp(conversationId, () async {
      try {
        return await _saveOnceNewest(
          conversationId,
          generation,
          await extendFrom(_fetchedPages(conversationId, generation)),
        );
      } on ChatConversationNotFoundException {
        return window;
      } on ChatException {
        if (window.fetched.isNotEmpty || _isHistoryDeleted(conversationId)) {
          return window;
        }
        return await extendFrom(_savedPages(conversationId));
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
      _historyStates[conversationId] = ConversationHistoryState(
        oldestVerifiedServerMessageId: window.messages.first.serverMessageId,
        hasMoreOlder: window.hasOlder,
      );
    }
    return MessageWindow(messages: window.messages, hasOlder: window.hasOlder);
  }

  bool _arrivedLiveSinceFetch(IncomingChatMessage message) {
    final arrival =
        _liveArrivals[(message.conversationId, message.serverMessageId!)];
    return arrival != null && arrival > _liveMessagesBeforeFetch[message]!;
  }

  bool _isHistoryDeleted(String conversationId) =>
      _inFlightHistoryOps[conversationId]!.deleted;

  void _ensureHistoryLoadCurrent(String conversationId, int generation) {
    if (_isHistoryDeleted(conversationId) ||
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

  Future<void> renameConversation({
    required String conversationId,
    required String rawTitle,
  }) async {
    final normalizedTitle = validateConversationTitle(rawTitle);
    final title = await _gatewayClient.renameConversation(
      conversationId: conversationId,
      title: normalizedTitle,
    );
    _duringSync?.conversationIds.add(conversationId);
    await _conversations.updateTitle(conversationId, title: title);
  }

  Future<void> deleteConversation(String conversationId) async {
    await _gatewayClient.deleteConversation(conversationId: conversationId);
    _invalidateConversationHistory(conversationId);
    await _localStore.deleteConversation(conversationId);
    _emitDeletedConversation(conversationId);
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
    await _unsentSubscription?.cancel();
    _unsentSubscription = null;
    _hasUnsent = false;
    _updateBackgroundSending();
    await _networkSubscription?.cancel();
    _networkSubscription = null;
    _network = ChatNetwork.unknown;
    await _eventsSubscription?.cancel();
    _eventsSubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    await _pendingEventQueue;
    _clearAllLiveState();
    _failedTurns.clear();
    _historyStates.clear();
    _setConnectionSnapshot(const ChatConnectionSnapshot.initial());
    await _gatewayClient.disconnect();
  }

  Future<Uint8List> downloadAttachment(ChatAttachment attachment) =>
      _attachments.load(attachment);

  /// What the user types in its chat becomes part of it. Null without a call.
  CallInChat? call;

  /// Hermes knows the chat by [conversationId], or by a new ID.
  Future<OutboxMessage> enqueueNewConversation(
    String text, {
    String? conversationId,
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlAndroid = false,
  }) {
    return enqueueMessage(
      conversationId: conversationId ?? _idGenerator.nextConversationId(),
      rawText: text,
      inboxCardId: inboxCardId,
      attachments: attachments,
      canShowScreen: canShowScreen,
      canControlAndroid: canControlAndroid,
    );
  }

  Future<OutboxMessage> enqueueMessage({
    required String conversationId,
    required String rawText,
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlAndroid = false,
    bool fromLive = false,
    List<SpokenTurn> callContext = const [],
    List<SpokenLine> spokenLines = const [],
  }) async {
    final call = fromLive || isSlashCommandText(rawText) ? null : this.call;
    if (call != null && call.conversationId == conversationId) {
      final (:context, :lines) = call.takeSpokenBefore(rawText.trim());
      final message = await _enqueue(
        OutboxMessage(
          clientMessageId: _idGenerator.nextClientMessageId(),
          conversationId: conversationId,
          attachments: attachments,
          canShowScreen: canShowScreen,
          canControlAndroid: canControlAndroid,
          fromLive: true,
          wasTyped: true,
          callContext: context,
          spokenLines: lines,
          text: rawText,
          createdAt: _now(),
        ),
      );
      call.followTyped(message);
      return message;
    }
    return await _enqueue(
      OutboxMessage(
        inboxCardId: inboxCardId,
        clientMessageId: _idGenerator.nextClientMessageId(),
        conversationId: conversationId,
        attachments: attachments,
        canShowScreen: canShowScreen,
        canControlAndroid: canControlAndroid,
        fromLive: fromLive,
        callContext: callContext,
        spokenLines: spokenLines,
        text: rawText,
        createdAt: _now(),
      ),
    );
  }

  Future<OutboxMessage> _enqueue(OutboxMessage outboxMessage) async {
    final OutboxMessage(:conversationId, :inboxCardId) = outboxMessage;
    _failedTurns.remove(conversationId);
    if (inboxCardId == null &&
        _activeTurnConversations.contains(conversationId)) {
      await _outbox.enqueue(outboxMessage);
      return outboxMessage;
    }
    await _localStore.enqueueLocalMessage(outboxMessage);
    if (inboxCardId != null) {
      _historyStates[conversationId] = const ConversationHistoryState(
        hasMoreOlder: false,
      );
    }
    return outboxMessage;
  }

  /// Keeps what was said in a Live call after its last request. Without a
  /// connection it is lost.
  Future<void> addEndOfCall(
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

  /// Keeps a Live call in which Hermes was asked nothing, once there is a
  /// connection. Returns the ID of its message, or null when it is lost.
  Future<int?> addCall(
    String conversationId,
    String clientMessageId,
    List<SpokenLine> lines,
  ) async {
    final mailboxId = _activeTarget?.mailboxId;
    var isConnected = _isGatewayConnected || await _nextConnection();
    while (isConnected && _activeTarget?.mailboxId == mailboxId) {
      try {
        return await _gatewayClient.addSpokenLines(
          conversationId: conversationId,
          lines: lines,
          clientMessageId: clientMessageId,
        );
      } on ChatGatewayUnavailableException {
        isConnected = await _nextConnection();
      } on ChatException {
        return null;
      }
    }
    return null;
  }

  Future<bool> _nextConnection() => connectionStates
      .map((state) => state == ChatGatewayConnectionState.connected)
      .firstWhere((isConnected) => isConnected, orElse: () => false);

  Future<void> flushOutbox({bool userInitiated = false}) {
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
    final existing = await _outbox.findByClientMessageId(clientMessageId);
    if (existing == null || existing.status != OutboxMessageStatus.failed) {
      return;
    }
    await _outbox.markPending(clientMessageId);
    if (_isGatewayConnected) {
      await flushOutbox();
      return;
    }
    unawaited(reconnectNow());
  }

  /// Keeps a message that isn't on its way yet from being sent, unless the user
  /// retries it. Returns false for any other.
  Future<bool> cancelUnsent(String clientMessageId) =>
      _outbox.cancelPending(clientMessageId);

  Future<OutboxMessage> retryFailedTurn(String conversationId) async {
    final queued = await enqueueMessage(
      conversationId: conversationId,
      rawText: retryTurnCommandText,
    );
    unawaited(flushOutbox(userInitiated: true));
    return queued;
  }

  Future<bool> stopTurn(String conversationId) async {
    if (!_stoppingConversations.add(conversationId)) {
      return true;
    }
    _emitStoppingConversations();
    try {
      final stopped = await _gatewayClient.stopTurn(
        conversationId: conversationId,
      );
      if (!stopped) {
        _clearConversationLiveState(conversationId);
      }
      return stopped;
    } finally {
      _stoppingConversations.remove(conversationId);
      _emitStoppingConversations();
    }
  }

  Future<bool> respondToPrompt({
    required String promptId,
    required ChatPromptResponse response,
  }) async {
    final prompt = _openPrompts[promptId];
    if (prompt == null || !_respondingPromptIds.add(promptId)) {
      return false;
    }
    _emitRespondingPromptIds();
    try {
      await _gatewayClient.respondToPrompt(
        promptId: promptId,
        conversationId: prompt.conversationId,
        response: response,
      );
      _recordAnsweredPromptStep(
        prompt: prompt,
        response: response,
        answeredAt: _now().toUtc(),
      );
      _closePrompt(promptId);
      return true;
    } on ChatConversationNotFoundException {
      _closePrompt(promptId);
      return false;
    } on ChatConversationConflictException {
      _closePrompt(promptId);
      return false;
    } finally {
      if (_respondingPromptIds.remove(promptId)) {
        _emitRespondingPromptIds();
      }
    }
  }

  Future<void> refreshCommands() async {
    try {
      _setCommands(await _gatewayClient.fetchCommands());
    } on ChatException {
      return;
    }
  }

  Future<void> clearAllLocalData() async {
    _cancelOutboxRetry();
    _invalidateHistoryOperations();
    _clearAllLiveState();
    _failedTurns.clear();
    _historyStates.clear();
    _setCommands(const []);
    await Future.wait([_attachments.clear(), _localStore.clearAll()]);
  }

  bool get _isGatewayConnected =>
      _gatewayClient.connectionState == ChatGatewayConnectionState.connected;

  bool _isTargetStale(ChatGatewayTarget target) =>
      !identical(_activeTarget, target);

  Future<void> _attemptConnect(
    ChatGatewayTarget target,
    _ConnectTrigger trigger,
  ) {
    return _connectTask ??= _runConnect(target, trigger).whenComplete(() {
      _connectTask = null;
      if (_isTargetStale(target) || _refusedDeviceId != null || isConnected) {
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
      await _outbox.resetInFlightToPending();
    }
    if (trigger != _ConnectTrigger.automatic) await _refreshNetwork(target);
    if (_isTargetStale(target) ||
        _network == ChatNetwork.offline ||
        isConnected) {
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
      await _outbox.resetInFlightToPending();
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
      _updateBackgroundSending();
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

  bool get _canSendOutbox => _isGatewayConnected && !_isOutboxHeld;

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

  Future<void> _recordStatus(IncomingChatMessage message) async {
    final chat = await _conversations.findById(message.conversationId);
    if (chat == null) return;
    _recordedMessagesController.add(
      await _localStore.recordServerMessage(message),
    );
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
    final isWaiting = await _outbox.markSending(message.clientMessageId);
    if (!isWaiting) return;
    try {
      final receipt = await _gatewayClient.sendMessage(message);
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
    } on ChatSendRejectedException {
      await _outbox.markFailed(message.clientMessageId);
    } on ChatUnauthorizedException {
      await _outbox.markFailed(message.clientMessageId);
    } on ChatGatewayUnavailableException catch (error) {
      _isOutboxHeld = true;
      await _outbox.markPending(message.clientMessageId);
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
    late final Timer timer;
    timer = _startTimer(delay, () {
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
    final generation = ++_backgroundSyncGeneration;
    _pendingHistorySync
      ..clear()
      ..addAll(summaries.map((item) => item.conversationId));
    if (summaries.isEmpty) return;
    late final Future<void> runFuture;
    runFuture = _runBackgroundDeltaSync(summaries, generation).whenComplete(() {
      if (identical(_backgroundSyncFuture, runFuture)) {
        _pendingHistorySync.clear();
        _backgroundSyncFuture = null;
      }
    });
    _backgroundSyncFuture = runFuture;
    unawaited(runFuture);
  }

  Future<void> _runBackgroundDeltaSync(
    List<HistorySync> summaries,
    int generation,
  ) async {
    final remaining = summaries.iterator;
    var stopped = false;
    Future<void> syncRemaining() async {
      while (!stopped &&
          _isBackgroundSyncCurrent(generation) &&
          remaining.moveNext()) {
        try {
          await _syncSingleSummaryInBackground(remaining.current, generation);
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
    HistorySync summary,
    int generation,
  ) async {
    final conversationId = summary.conversationId;
    final serverLatestId = summary.serverId;
    bool isCurrent() =>
        _isBackgroundSyncCurrent(generation) &&
        _pendingHistorySync.contains(conversationId);

    if (serverLatestId == null || serverLatestId <= summary.cachedId) {
      await _runSerializedHistoryOp(conversationId, () async {
        if (!isCurrent() || _hasVerifiedNewestPage(conversationId)) return;
        await _reconcileHistoryPage(
          conversationId,
          generation: _connectionGeneration,
          backgroundGeneration: generation,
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
    return _cursorAfter(page, afterId);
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
      _historyStates[conversationId] = current.copyWith(isLoadingOlder: true);
    }
    try {
      final page = await _gatewayClient.fetchHistory(
        conversationId: conversationId,
        beforeId: beforeId,
        limit: _historyPageSize,
        fingerprint: saved?.fingerprint,
      );
      if (!_isSyncGenerationCurrent(generation) ||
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
      _historyStates[conversationId] = keepsOlderPages
          ? current.copyWith(hasVerifiedNewestPage: hasVerifiedNewestPage)
          : ConversationHistoryState(
              oldestVerifiedServerMessageId: verifiedId ?? beforeId,
              hasMoreOlder: page.hasMore,
              hasVerifiedNewestPage: hasVerifiedNewestPage,
            );
    } on ChatConversationNotFoundException {
      return;
    } on ChatGatewayUnavailableException {
      return;
    } on ChatUnauthorizedException {
      return;
    } finally {
      if (beforeId != null) {
        _clearLoadingOlderFlag(conversationId, generation: generation);
      }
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
    if (existing == null) return;
    _historyStates[conversationId] = existing.copyWith(isLoadingOlder: false);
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
    _duringSync?.conversationIds.add(id);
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
    return _connectionGeneration == generation && _isGatewayConnected;
  }

  bool _isBackgroundSyncCurrent(int generation) =>
      _backgroundSyncGeneration == generation && _isGatewayConnected;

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
    _historyStates.clear();
    final target = _activeTarget;
    if (target == null ||
        !wasConnected ||
        _refusedDeviceId != null ||
        _backgroundSuspended) {
      return;
    }
    unawaited(_outbox.resetInFlightToPending());
    _markUnreachable(reason: ChatUnreachableReason.hermes);
    if (_connectTask != null) return;
    if (_network == ChatNetwork.offline) {
      _pauseOffline();
      return;
    }
    _scheduleReconnect(target, delay: Duration.zero);
  }

  Future<void> _flushAfterExternalReconnect() async {
    await _outbox.resetInFlightToPending();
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
            _connectionSnapshot.disconnectedSince ?? _now().toUtc(),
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
    late final Timer timer;
    timer = _startTimer(delay, () {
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
    _setConnectionSnapshot(const ChatConnectionSnapshot.connected());
  }

  void _setConnectionSnapshot(ChatConnectionSnapshot next) {
    if (_connectionSnapshot == next) {
      return;
    }
    _connectionSnapshot = next;
    _connectionSnapshotController.add(next);
  }

  void _enqueueEvent(ChatGatewayEvent event) {
    final previous = _pendingEventQueue ?? Future<void>.value();
    late final Future<void> current;
    current = previous.whenComplete(() => _applyEvent(event)).whenComplete(() {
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
        ..._historyStates.all.keys,
      ].forEach(_requireHistoryCheck);
      rethrow;
    }
    _appliedEvents.add(event);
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
      case ChatNoticeSeenEvent(:final seenId):
        if (_seenNotices.hasListener) {
          _heldNotices.remove(seenId);
          _seenNotices.add(seenId);
        }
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
        final reads = _duringSync?.reads;
        if (reads != null && throughId > (reads[conversationId] ?? 0)) {
          reads[conversationId] = throughId;
        }
        await _conversations.markRead(
          conversationId,
          lastReadMessageId: throughId,
        );
        _showRead({conversationId: throughId});
      case ChatInboxEvent(:final card):
        _duringSync?.cardIds.add(card.cardId);
        await _localStore.upsertInboxCards([card]);
        if (card.isRead && _readPositions.hasListener) {
          final through = await inboxReadThrough();
          if (through != null) {
            _readPositions.add({inboxConversationId: through});
          }
        }
      case ChatIncomingMessageEvent(:final message) when message.isOnlyStatus:
        await _recordStatus(message);
      case ChatIncomingMessageEvent(:final message):
        _duringSync?.conversationIds.add(message.conversationId);
        if (message.serverMessageId case final id?) {
          _inFlightHistoryOps[message.conversationId]?.liveIds.add(id);
          _liveArrivals[(message.conversationId, id)] = ++_liveMessageCount;
        }
        final stored = await _localStore.recordServerMessage(message);
        _recordedMessagesController.add(stored);
        if (message.clientMessageId case final id?) {
          _removePending(message.conversationId, id);
        }
        for (final id in message.mergedClientMessageIds) {
          _removePending(message.conversationId, id);
        }
        if (message.steps != null) {
          _streamingDrafts.remove(message.conversationId);
          _liveActivitySteps.remove(message.conversationId);
        }
      case ChatSpokenLinesEvent():
        await _localStore.applySpokenLines(event);
      case ChatTurnEvent():
        _handleTurnEvent(event);
      case ChatDeltaEvent(:final conversationId, :final delta, :final reset):
        _applyDelta(conversationId: conversationId, delta: delta, reset: reset);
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
          _duringSync?.emojiConversationIds.add(event.conversationId);
        } else {
          _duringSync?.conversationIds.add(event.conversationId);
        }
        await _localStore.applyConversationEvent(event);
        if (event.action == ChatConversationAction.deleted) {
          _emitDeletedConversation(event.conversationId);
        }
      case ChatPromptEvent(:final prompt):
        _openPrompt(prompt);
      case ChatPromptClosedEvent(:final promptId):
        _closePrompt(promptId);
      case ChatDeviceRequestEvent():
        if (_isGatewayConnected) _deviceRequests.add(event);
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
      _streamingDrafts.remove(conversationId);
      _liveActivitySteps.remove(conversationId);
      _failedTurns.remove(conversationId);
      if (added || isOther) {
        _emitActiveTurns();
      }
      return;
    }
    _clearConversationLiveState(conversationId);
    if (event.status == ChatTurnStatus.failed) {
      _failedTurns[conversationId] = (error: event.error);
      return;
    }
    _failedTurns.remove(conversationId);
  }

  void _applyDelta({
    required String conversationId,
    required String delta,
    required bool reset,
  }) {
    if (!_activeTurnConversations.contains(conversationId)) {
      return;
    }
    if (delta.isEmpty) {
      if (reset) {
        _streamingDrafts.remove(conversationId);
      }
      return;
    }
    final existing = _streamingDrafts[conversationId];
    // While a chat isn't open, Hermes only sends the beginning of its reply.
    if (reset &&
        existing != null &&
        !_openConversationIds.contains(conversationId) &&
        isPreviewOf(delta, existing.text)) {
      return;
    }
    _streamingDrafts[conversationId] = existing != null && !reset
        ? (text: existing.text + delta, generation: existing.generation)
        : (text: delta, generation: _nextDraftGeneration++);
  }

  ConversationHistoryState _historyStateOf(String conversationId) =>
      _historyStates[conversationId] ?? const ConversationHistoryState();

  bool _hasVerifiedNewestPage(String conversationId) =>
      _historyStateOf(conversationId).hasVerifiedNewestPage;

  void _requireHistoryCheck(String conversationId) {
    _inFlightHistoryOps[conversationId]?.missedChange = true;
    final state = _historyStates[conversationId];
    if (state == null) return;
    _historyStates[conversationId] = state.copyWith(
      hasVerifiedNewestPage: false,
    );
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
    _upsertLiveStep(conversationId, step);
  }

  void _appendActivityStepText({
    required String conversationId,
    required String stepId,
    required String delta,
  }) {
    final previous = _liveActivitySteps[conversationId]
        ?.where((candidate) => candidate.stepId == stepId)
        .firstOrNull;
    if (previous == null) return;
    _upsertLiveStep(
      conversationId,
      ActivityStep(
        stepId: stepId,
        kind: previous.kind,
        status: previous.status,
        text: '${previous.text ?? ''}$delta',
      ),
    );
  }

  void _upsertLiveStep(
    String conversationId,
    ActivityStep step, {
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
      nextSteps[existingIndex] = ActivityStep(
        stepId: step.stepId,
        kind: step.kind,
        status: step.status,
        durationMs: step.durationMs ?? previous.durationMs,
        text: step.text ?? previous.text,
        toolName: step.toolName ?? previous.toolName,
        arguments: step.arguments ?? previous.arguments,
        result: step.result ?? previous.result,
        error: step.error ?? previous.error,
      );
    } else {
      nextSteps.add(step);
    }
    _liveActivitySteps[conversationId] = List<ActivityStep>.unmodifiable(
      nextSteps,
    );
  }

  void _clearConversationLiveState(
    String conversationId, {
    bool clearPrompts = false,
  }) {
    _turnMessageIds.remove(conversationId);
    if (_activeTurnConversations.remove(conversationId)) {
      _emitActiveTurns();
    }
    _streamingDrafts.remove(conversationId);
    _liveActivitySteps.remove(conversationId);
    _suppressedClarifyStepIds.remove(conversationId);
    for (final prompt in {..._suspendedPrompts, ..._openPrompts}.values) {
      if (prompt.conversationId == conversationId &&
          (clearPrompts || prompt.kind == ChatPromptKind.question)) {
        _closePrompt(prompt.promptId);
      }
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
    _streamingDrafts.clear();
    _liveActivitySteps.clear();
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
    _failedTurns.remove(prompt.conversationId);
    return _activeTurnConversations.add(prompt.conversationId);
  }

  void _openPrompt(ChatActivePrompt prompt) {
    _duringSync?.promptIds.add(prompt.promptId);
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
    _duringSync?.promptIds.add(promptId);
    _suspendedPrompts.remove(promptId);
    _heldNotices.onPromptClosed(promptId);
    if (_openPrompts.remove(promptId) != null) _emitOpenPrompts();
  }

  void _recordAnsweredPromptStep({
    required ChatActivePrompt prompt,
    required ChatPromptResponse response,
    required DateTime answeredAt,
  }) {
    final answer = switch (prompt.content) {
      final ChatQuestionPrompt question => _describeAnswer(question, response),
      final ChatApprovalPrompt approval => _describeDecision(
        approval,
        response,
      ),
      ChatModelPickerPrompt() ||
      ChatChoicePickerPrompt() ||
      ChatSlashConfirmPrompt() => null,
    };
    if (answer == null) {
      return;
    }
    final conversationId = prompt.conversationId;
    if (!_activeTurnConversations.contains(conversationId)) return;
    final clarify = prompt.kind == ChatPromptKind.question
        ? _suppressRunningClarifySteps(conversationId)
        : null;
    final elapsedMs = answeredAt.difference(prompt.timestamp).inMilliseconds;
    _upsertLiveStep(
      conversationId,
      ActivityStep(
        stepId: clarify?.replacedStepId ?? prompt.promptId,
        kind: ActivityStepKind.tool,
        status: ActivityStepStatus.completed,
        durationMs: elapsedMs < 0 ? 0 : elapsedMs,
        toolName: answer.toolName,
        arguments: jsonEncode(answer.arguments),
        result: jsonEncode(answer.result),
      ),
      baseSteps: clarify?.retained,
    );
  }

  ({List<ActivityStep> retained, String? replacedStepId})
  _suppressRunningClarifySteps(String conversationId) {
    final existing =
        _liveActivitySteps[conversationId] ?? const <ActivityStep>[];
    final retained = <ActivityStep>[];
    String? replacedStepId;
    for (final candidate in existing) {
      if (_isRunningRawClarifyStep(candidate)) {
        _suppressedClarifyStepIds
            .putIfAbsent(conversationId, () => <String>{})
            .add(candidate.stepId);
        replacedStepId ??= candidate.stepId;
        continue;
      }
      retained.add(candidate);
    }
    return (retained: retained, replacedStepId: replacedStepId);
  }

  _AnsweredPrompt? _describeAnswer(
    ChatQuestionPrompt question,
    ChatPromptResponse response,
  ) {
    final answer = switch (response) {
      ChatSingleChoiceResponse(:final choice) => choice,
      ChatMultiChoiceResponse(:final choices) => choices.join(', '),
      ChatFreeTextResponse(:final text) => text.trim(),
      ChatSkipQuestionResponse() => skippedPromptAnswerLabel,
      ChatApprovalDecisionResponse() ||
      ChatModelSelectionResponse() ||
      ChatCancelPromptResponse() => null,
    };
    if (answer == null) {
      return null;
    }
    return (
      toolName: clarifyToolName,
      arguments: {stepFieldQuestion: question.question},
      result: {stepFieldAnswer: answer},
    );
  }

  _AnsweredPrompt? _describeDecision(
    ChatApprovalPrompt approval,
    ChatPromptResponse response,
  ) {
    if (response is! ChatApprovalDecisionResponse) return null;
    final arguments = <String, Object?>{
      stepFieldCommand: approval.command,
      stepFieldReason: ?approvalReason(approval),
    };
    return (
      toolName: approvalToolName,
      arguments: arguments,
      result: {
        stepFieldDecision: response.label,
        stepFieldChoice: response.choice,
      },
    );
  }

  void _updateAwaitingReply() => _gatewayClient.setAwaitingReply(
    awaiting: _activeTurnConversations.any(
      (conversation) => openPromptsFor(conversation).isEmpty,
    ),
  );

  void _emitActiveTurns() {
    _updateAwaitingReply();
    _activeTurnsController.add(activeTurnConversations);
  }

  void _emitStoppingConversations() =>
      _stoppingTurnsController.add(stoppingConversations);

  void _emitOpenPrompts() {
    _updateAwaitingReply();
    _openPromptsController.add(openPrompts);
  }

  void _emitRespondingPromptIds() =>
      _respondingPromptIdsController.add(respondingPromptIds);

  void _setCommands(List<SlashCommand> next) {
    final immutable = List<SlashCommand>.unmodifiable(next);
    if (listsEqual(_commands, immutable)) {
      return;
    }
    _commands = immutable;
    _commandsController.add(_commands);
  }

  void _emitDeletedConversation(String conversationId) {
    _clearConversationLiveState(conversationId, clearPrompts: true);
    _failedTurns.remove(conversationId);
    _historyStates.remove(conversationId);
    _heldNotices.onDeleted(conversationId);
    _readDeliveries.remove(conversationId)?.retry?.cancel();
    _invalidateConversationHistory(conversationId);
    if (_pendingMessages.remove(conversationId) != null) {
      _pendingChanges.add(conversationId);
    }
    _deletedConversationsController.add(conversationId);
  }
}

Map<String, String> _draftTexts(Map<String, _StreamingDraft> drafts) =>
    drafts.map((id, draft) => MapEntry(id, draft.text));

int? _cursorAfter(ChatHistoryPage page, int afterId) {
  final last = page.messages.lastOrNull?.serverMessageId;
  return page.hasMore && last != null && last > afterId ? last : null;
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
      step.toolName?.trim().toLowerCase() == clarifyToolName;
}
