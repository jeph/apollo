import 'dart:async';

import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:flutter/foundation.dart';

final class ChatController extends ChangeNotifier {
  new({required ChatService service}) : this._(service, {}, {});

  new _(this._service, this._transientUnread, this._seenPrompts)
    : _connectionSnapshot = _service.connectionSnapshot,
      _activeTurnConversations = _service.activeTurnConversations,
      _stoppingConversations = _service.stoppingConversations,
      _streamingDrafts = _service.streamingDrafts,
      _liveActivitySteps = _service.liveActivitySteps,
      _activePrompts = _service.activePrompts,
      _respondingPromptIds = _service.respondingPromptIds,
      _slashCommands = _service.commands,
      _failedTurns = _service.failedTurns,
      _historyStates = _service.historyStates {
    _inboxSub = _service.watchInbox().listen((cards) {
      _inboxCards = cards;
      _threadCards = {
        for (final card in cards)
          if (card.conversationId case final String id) id: card,
      };
      notifyListeners();
    });
    _conversationsSub = _service.watchConversations().listen((items) {
      _conversations = items;
      _unread = {
        for (final item in items)
          if (item.hasUnread) item.id,
      };
      notifyListeners();
    });
    _activeTurnsSub = _service.watchActiveTurnConversations().listen((active) {
      _activeTurnConversations = active;
      notifyListeners();
    });
    _stoppingTurnsSub = _service.watchStoppingConversations().listen((
      stopping,
    ) {
      _stoppingConversations = stopping;
      notifyListeners();
    });
    _streamingDraftsSub = _service.watchStreamingDrafts().listen((drafts) {
      _streamingDrafts = drafts;
      notifyListeners();
    });
    _liveActivityStepsSub = _service.watchLiveActivitySteps().listen((steps) {
      _liveActivitySteps = steps;
      notifyListeners();
    });
    _activePromptsSub = _service.watchActivePrompts().listen((prompts) {
      final previousPromptId = activePrompt?.promptId;
      _activePrompts = prompts;
      _seenPrompts.removeWhere(
        (id, promptId) => prompts[id]?.promptId != promptId,
      );
      if (activePrompt?.promptId != previousPromptId) {
        _promptError = null;
      }
      notifyListeners();
    });
    _respondingPromptIdsSub = _service.watchRespondingPromptIds().listen((ids) {
      _respondingPromptIds = ids;
      notifyListeners();
    });
    _commandsSub = _service.watchCommands().listen((commands) {
      _slashCommands = commands;
      notifyListeners();
    });
    _failedTurnsSub = _service.watchFailedTurns().listen((failed) {
      _failedTurns = failed;
      notifyListeners();
    });
    _historyStatesSub = _service.watchHistoryStates().listen((states) {
      _historyStates = states;
      notifyListeners();
    });
    _recordedMessagesSub = _service.watchRecordedMessages().listen(
      _handleRecordedMessage,
    );
    _deletedConversationsSub = _service.watchDeletedConversations().listen(
      _handleDeletedConversation,
    );
    _connectionSnapshotSub = _service.watchConnectionSnapshot().listen((
      snapshot,
    ) {
      final wasConnected = _connectionSnapshot.isConnected;
      _connectionSnapshot = snapshot;
      notifyListeners();
      if (!wasConnected && snapshot.isConnected) {
        final activeId = _activeConversationId;
        if (activeId != null) {
          unawaited(_service.reconcileConversationOnOpen(activeId));
        }
      }
    });
  }

  final ChatService _service;

  late final StreamSubscription<List<InboxCard>> _inboxSub;
  late final StreamSubscription<List<Conversation>> _conversationsSub;
  late final StreamSubscription<Set<String>> _activeTurnsSub;
  late final StreamSubscription<Set<String>> _stoppingTurnsSub;
  late final StreamSubscription<Map<String, StreamingDraft>>
  _streamingDraftsSub;
  late final StreamSubscription<Map<String, List<ActivityStep>>>
  _liveActivityStepsSub;
  late final StreamSubscription<Map<String, ChatActivePrompt>>
  _activePromptsSub;
  late final StreamSubscription<Set<String>> _respondingPromptIdsSub;
  late final StreamSubscription<List<SlashCommand>> _commandsSub;
  late final StreamSubscription<Map<String, FailedTurnState>> _failedTurnsSub;
  late final StreamSubscription<Map<String, ConversationHistoryState>>
  _historyStatesSub;
  late final StreamSubscription<ChatMessage> _recordedMessagesSub;
  late final StreamSubscription<String> _deletedConversationsSub;
  late final StreamSubscription<ChatConnectionSnapshot> _connectionSnapshotSub;

  StreamSubscription<Conversation?>? _activeConversationSub;
  StreamSubscription<List<ChatMessage>>? _activeMessagesSub;
  StreamSubscription<List<OutboxMessage>>? _activeOutboxSub;

  List<InboxCard> _inboxCards = const [];
  Map<String, InboxCard> _threadCards = const {};
  InboxCard? _replyDraft;
  bool _showingInbox = false;
  List<Conversation> _conversations = const [];
  Set<String> _unread = const {};
  final Set<String> _transientUnread;
  final Map<String, String> _seenPrompts;
  int? _lastVisibleMessage;
  String? _activeConversationId;
  Conversation? _activeConversation;
  List<ChatMessage> _activeMessages = const [];
  List<ChatMessage> _pendingRecordedMessages = const [];
  List<OutboxMessage> _activeOutbox = const [];
  List<ChatTimelineEntry> _activeTimeline = const [];
  Set<String> _activeTurnConversations;
  Set<String> _stoppingConversations;
  Map<String, StreamingDraft> _streamingDrafts;
  Map<String, List<ActivityStep>> _liveActivitySteps;
  Map<String, ChatActivePrompt> _activePrompts;
  Set<String> _respondingPromptIds;
  List<SlashCommand> _slashCommands;
  Map<String, FailedTurnState> _failedTurns;
  Map<String, ConversationHistoryState> _historyStates;
  ChatConnectionSnapshot _connectionSnapshot;
  String? _composerError;
  String? _promptError;
  bool _isSyncing = false;
  bool _isDisposed = false;

  List<InboxCard> get inboxCards => _inboxCards;

  bool get showingInbox => _showingInbox;

  InboxCard? get activeInboxCard =>
      _replyDraft ?? _threadCards[_activeConversationId];

  List<Conversation> get conversations => _conversations;

  ChatController createView() =>
      ChatController._(_service, _transientUnread, _seenPrompts);

  Stream<Notice> get notices => _service.watchNotices();

  Stream<String> get deletedConversations =>
      _service.watchDeletedConversations();

  void receiveNotice(Notice notice, {required bool foreground}) {
    if (foreground) unawaited(_service.acknowledge(notice.eventId));
    if (notice.kind == NoticeKind.failure || notice.kind == NoticeKind.reply) {
      if (_transientUnread.add(notice.conversationId)) notifyListeners();
    }
  }

  bool isConversationUnread(String id) {
    final prompt = _activePrompts[id];
    return _unread.contains(id) ||
        _transientUnread.contains(id) ||
        (prompt != null &&
            prompt.kind.isTurnBound &&
            _seenPrompts[id] != prompt.promptId);
  }

  void markVisibleConversationRead() {
    final id = _activeConversationId;
    if (id == null) return;
    _transientUnread.remove(id);
    final prompt = _activePrompts[id];
    if (prompt != null && prompt.kind.isTurnBound) {
      _seenPrompts[id] = prompt.promptId;
    }
    final latest = _activeConversation?.latestMessageId;
    if (latest == null ||
        latest == _lastVisibleMessage ||
        !_activeConversation!.hasUnread ||
        !_activeMessages.reversed.any((m) => m.serverMessageId == latest)) {
      return;
    }
    _lastVisibleMessage = latest;
    unawaited(_service.markRead(id, latest));
  }

  String? get activeConversationId => _activeConversationId;

  Conversation? get activeConversation => _activeConversation;

  List<ChatTimelineEntry> get activeTimeline => _activeTimeline;

  ChatConnectionSnapshot get connectionSnapshot => _connectionSnapshot;

  ChatGatewayConnectionState get connectionState => _connectionSnapshot.state;

  String? get composerError => _composerError;

  String? get promptError => _promptError;

  bool get isSyncing => _isSyncing;

  Set<String> get activeTurnConversations => _activeTurnConversations;

  Map<String, FailedTurnState> get failedTurns => _failedTurns;

  bool isConversationWorking(String conversationId) =>
      _activeTurnConversations.contains(conversationId);

  String? streamingTextFor(String conversationId) =>
      _streamingDrafts[conversationId]?.text;

  List<ActivityStep> liveActivityStepsFor(String conversationId) =>
      _liveActivitySteps[conversationId] ?? const [];

  List<SlashCommand> get slashCommands => _slashCommands;

  Map<String, ChatActivePrompt> get activePrompts => _activePrompts;

  ChatActivePrompt? activePromptFor(String conversationId) =>
      _activePrompts[conversationId];

  ChatActivePrompt? get activePrompt => _activeConversationId == null
      ? null
      : _activePrompts[_activeConversationId];

  bool get isActivePromptResponding {
    final prompt = activePrompt;
    return prompt != null && _respondingPromptIds.contains(prompt.promptId);
  }

  bool get isActiveConversationWorking =>
      _activeConversationId != null &&
      _activeTurnConversations.contains(_activeConversationId);

  bool get isActiveConversationStopping =>
      _activeConversationId != null &&
      _stoppingConversations.contains(_activeConversationId);

  String? get activeStreamingText => _activeConversationId == null
      ? null
      : _streamingDrafts[_activeConversationId]?.text;

  List<ActivityStep> get activeLiveActivitySteps =>
      _activeConversationId == null
      ? const []
      : liveActivityStepsFor(_activeConversationId!);

  FailedTurnState? get activeFailedTurn => _activeConversationId == null
      ? null
      : _failedTurns[_activeConversationId];

  bool get isLoadingOlderHistory =>
      _activeConversationId != null &&
      (_historyStates[_activeConversationId]?.isLoadingOlder ?? false);

  bool get canLoadOlderHistory {
    final activeId = _activeConversationId;
    if (activeId == null || !_connectionSnapshot.isConnected) {
      return false;
    }
    final state = _historyStates[activeId];
    if (state == null) {
      return true;
    }
    return !state.isLoadingOlder && state.hasMoreOlder;
  }

  DateTime now() => _service.now();

  Future<void> attachGateway(ChatGatewayTarget target) {
    return _service.connect(target);
  }

  Future<void> detachGateway() {
    return _service.disconnect();
  }

  Future<void> reconnectNow() {
    return _service.reconnectNow();
  }

  Future<String?> syncConversations() async {
    if (_isSyncing) {
      return null;
    }
    _isSyncing = true;
    notifyListeners();
    try {
      await _service.syncConversations();
      return null;
    } on ChatException catch (error) {
      return error.message;
    } finally {
      _isSyncing = false;
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  Future<String?> renameConversation({
    required String conversationId,
    required String rawTitle,
  }) async {
    final validationError = conversationTitleValidationError(rawTitle);
    if (validationError != null) {
      return validationError;
    }
    try {
      await _service.renameConversation(
        conversationId: conversationId,
        rawTitle: rawTitle,
      );
      return null;
    } on ChatException catch (error) {
      return error.message;
    }
  }

  Future<String?> deleteConversation(String conversationId) async {
    try {
      await _service.deleteConversation(conversationId);
      return null;
    } on ChatException catch (error) {
      return error.message;
    }
  }

  Future<void> markInboxRead(int throughId) =>
      _service.markInboxRead(throughId);

  void openInbox() {
    _clearActiveConversationState();
    _showingInbox = true;
    notifyListeners();
  }

  void openInboxCard(InboxCard card) {
    final thread = card.conversationId;
    if (thread != null) {
      openConversation(thread);
      return;
    }
    _clearActiveConversationState();
    _replyDraft = card;
    notifyListeners();
  }

  void startNewConversation() {
    if (!_showingInbox &&
        _replyDraft == null &&
        _activeConversationId == null &&
        _composerError == null &&
        _promptError == null) {
      return;
    }
    _clearActiveConversationState();
    notifyListeners();
  }

  void openConversation(String conversationId) {
    _openConversation(conversationId, reconcileOnOpen: true);
  }

  Future<void> loadOlderHistory() async {
    final activeId = _activeConversationId;
    if (activeId == null) {
      return;
    }
    await _service.loadOlderHistory(activeId);
  }

  void _openConversation(
    String conversationId, {
    required bool reconcileOnOpen,
  }) {
    final validatedId = validateConversationId(conversationId);
    if (_activeConversationId == validatedId) {
      return;
    }
    _clearActiveConversationState();
    _activeConversationId = validatedId;

    _activeConversationSub = _service.watchConversation(validatedId).listen((
      conversation,
    ) {
      _activeConversation = conversation;
      notifyListeners();
    });
    _activeMessagesSub = _service.watchMessages(validatedId).listen((messages) {
      _activeMessages = messages;
      _prunePendingRecordedMessages();
      _rebuildTimeline();
      notifyListeners();
    });
    _activeOutboxSub = _service.watchOutbox(validatedId).listen((outbox) {
      _activeOutbox = outbox;
      _rebuildTimeline();
      notifyListeners();
    });

    notifyListeners();
    if (reconcileOnOpen) {
      unawaited(_service.reconcileConversationOnOpen(validatedId));
    }
  }

  Future<bool> submitMessage(String rawText) async {
    if (_showingInbox || _service.connectionSnapshot.isRelayUnreachable) {
      return false;
    }
    final validationError = outgoingMessageValidationError(rawText);
    if (validationError != null) {
      _composerError = validationError;
      notifyListeners();
      return false;
    }

    _composerError = null;
    final currentId = _activeConversationId;
    if (currentId != null) {
      await _service.enqueueMessage(
        conversationId: currentId,
        rawText: rawText,
      );
    } else if (!await _startThread(rawText)) {
      return false;
    }
    if (!_isDisposed) {
      unawaited(_service.flushOutbox());
    }
    return true;
  }

  Future<bool> _startThread(String rawText) async {
    final OutboxMessage enqueued;
    final draft = _replyDraft;
    try {
      enqueued = await _service.enqueueNewConversation(
        rawText,
        inboxCardId: draft?.cardId,
      );
    } on InboxReplyUnavailableException {
      if (!_isDisposed && identical(_replyDraft, draft)) {
        _composerError =
            'This card is no longer available to reply to. '
            'Open the Inbox to see its thread.';
        notifyListeners();
      }
      return false;
    }
    if (!_isDisposed &&
        identical(_replyDraft, draft) &&
        !_showingInbox &&
        _activeConversationId == null) {
      _openConversation(enqueued.conversationId, reconcileOnOpen: false);
    }
    return true;
  }

  Future<void> retryOutboxMessage(String clientMessageId) async {
    if (_service.connectionSnapshot.isRelayUnreachable) return;
    if (_composerError != null) {
      _composerError = null;
      notifyListeners();
    }
    await _service.retryOutboxMessage(clientMessageId);
  }

  Future<void> retryActiveFailedTurn() async {
    final activeId = _activeConversationId;
    if (activeId == null || _service.connectionSnapshot.isRelayUnreachable) {
      return;
    }
    if (_composerError != null) {
      _composerError = null;
      notifyListeners();
    }
    await _service.retryFailedTurn(activeId);
  }

  Future<bool> stopActiveTurn() async {
    final activeId = _activeConversationId;
    if (activeId == null || _service.connectionSnapshot.isUnreachable) {
      return false;
    }
    if (_composerError != null) {
      _composerError = null;
      notifyListeners();
    }
    try {
      return await _service.stopTurn(activeId);
    } on ChatException catch (error) {
      if (!_isDisposed) {
        _composerError = error.message;
        notifyListeners();
      }
      return false;
    }
  }

  Future<bool> respondToActivePrompt(ChatPromptResponse response) async {
    final activeId = _activeConversationId;
    if (activeId == null ||
        activePrompt == null ||
        _service.connectionSnapshot.isUnreachable) {
      return false;
    }
    if (_promptError != null) {
      _promptError = null;
      notifyListeners();
    }
    try {
      final receipt = await _service.respondToPrompt(
        conversationId: activeId,
        response: response,
      );
      return receipt?.accepted ?? false;
    } on ChatException catch (error) {
      if (!_isDisposed) {
        _promptError = error.message;
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> clearLocalData() async {
    _transientUnread.clear();
    _seenPrompts.clear();
    _clearActiveConversationState();
    await _service.clearAllLocalData();
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _handleDeletedConversation(String conversationId) {
    _transientUnread.remove(conversationId);
    _seenPrompts.remove(conversationId);
    if (_activeConversationId != conversationId) {
      return;
    }
    _clearActiveConversationState();
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _handleRecordedMessage(ChatMessage recorded) {
    if (recorded.conversationId != _activeConversationId) {
      return;
    }
    if (_activeMessages.any((message) => message.localId == recorded.localId)) {
      return;
    }
    _pendingRecordedMessages = [
      for (final existing in _pendingRecordedMessages)
        if (existing.localId != recorded.localId) existing,
      recorded,
    ];
    _rebuildTimeline();
    notifyListeners();
  }

  void _prunePendingRecordedMessages() {
    if (_pendingRecordedMessages.isEmpty) {
      return;
    }
    final persistedIds = <int>{
      for (final message in _activeMessages) message.localId,
    };
    _pendingRecordedMessages = [
      for (final pending in _pendingRecordedMessages)
        if (!persistedIds.contains(pending.localId)) pending,
    ];
  }

  void _rebuildTimeline() {
    final messages = _pendingRecordedMessages.isEmpty
        ? _activeMessages
        : <ChatMessage>[..._activeMessages, ..._pendingRecordedMessages];
    _activeTimeline = mergeConversationTimeline(
      messages: messages,
      outbox: _activeOutbox,
    );
  }

  void _clearActiveConversationState() {
    _showingInbox = false;
    _replyDraft = null;
    _composerError = null;
    _promptError = null;
    unawaited(_activeConversationSub?.cancel());
    unawaited(_activeMessagesSub?.cancel());
    unawaited(_activeOutboxSub?.cancel());
    _activeConversationSub = null;
    _activeMessagesSub = null;
    _activeOutboxSub = null;
    _activeConversationId = null;
    _lastVisibleMessage = null;
    _activeConversation = null;
    _activeMessages = const [];
    _pendingRecordedMessages = const [];
    _activeOutbox = const [];
    _activeTimeline = const [];
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_inboxSub.cancel());
    unawaited(_conversationsSub.cancel());
    unawaited(_activeTurnsSub.cancel());
    unawaited(_stoppingTurnsSub.cancel());
    unawaited(_streamingDraftsSub.cancel());
    unawaited(_liveActivityStepsSub.cancel());
    unawaited(_activePromptsSub.cancel());
    unawaited(_respondingPromptIdsSub.cancel());
    unawaited(_commandsSub.cancel());
    unawaited(_failedTurnsSub.cancel());
    unawaited(_historyStatesSub.cancel());
    unawaited(_recordedMessagesSub.cancel());
    unawaited(_deletedConversationsSub.cancel());
    unawaited(_connectionSnapshotSub.cancel());

    _clearActiveConversationState();
    super.dispose();
  }
}
