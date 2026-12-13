import 'dart:async';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:flutter/foundation.dart';

final class ChatPage {
  new _({this.conversationId, this.reply, this.inbox = false});

  final String? conversationId;
  final InboxCard? reply;
  final bool inbox;
  String draft = '';
  List<OutgoingAttachment> draftAttachments = const [];

  bool editingQueued = false;
  bool get _hasDraft =>
      editingQueued || draft.isNotEmpty || draftAttachments.isNotEmpty;

  void _restoreDraft(ChatPage previous) {
    draft = previous.draft;
    draftAttachments = previous.draftAttachments;
  }

  Object? get _draftId => conversationId ?? reply?.cardId;
  bool get _isNew => _draftId == null && !inbox;
}

final class ChatController extends ChangeNotifier {
  new({required ChatService service})
    : this._(service, {}, {}, [], ChatVisibility(service.setVisibility));

  new _(
    this._service,
    this._transientUnread,
    this._seenPrompts,
    this._history,
    this.visibility,
  ) : _connectionSnapshot = _service.connectionSnapshot,
      _activeTurnConversations = _service.activeTurnConversations,
      _stoppingConversations = _service.stoppingConversations,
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
    _pendingSub = _service.pendingChanges.listen((id) {
      if (_activeConversationId == id) notifyListeners();
    });
    _activeTurnsSub = _service.watchActiveTurnConversations().listen((active) {
      _activeTurnConversations = active;
      _rebuildTimeline();
      notifyListeners();
    });
    _stoppingTurnsSub = _service.watchStoppingConversations().listen((
      stopping,
    ) {
      _stoppingConversations = stopping;
      notifyListeners();
    });
    _updateStreamingDrafts(_service.streamingDrafts);
    _streamingDraftsSub = _service.watchStreamingDrafts().listen(
      _updateStreamingDrafts,
    );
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
  final ChatVisibility visibility;

  late final StreamSubscription<List<InboxCard>> _inboxSub;
  late final StreamSubscription<List<Conversation>> _conversationsSub;
  late final StreamSubscription<String> _pendingSub;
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
  final List<ChatPage>? _history;
  final _savedDrafts = <Object, ChatPage>{};
  ChatPage _page = ChatPage._();
  List<Conversation> _conversations = const [];
  Set<String> _unread = const {};
  final Set<String> _transientUnread;
  final Map<String, String> _seenPrompts;
  int? _lastVisibleMessage;
  String? get _activeConversationId => _page.conversationId;
  Conversation? _activeConversation;
  List<ChatMessage> _activeMessages = const [];
  List<ChatMessage> _pendingRecordedMessages = const [];
  List<OutboxMessage> _activeOutbox = const [];
  List<ChatTimelineEntry> _activeTimeline = const [];
  Set<String> _activeTurnConversations;
  Set<String> _stoppingConversations;
  final _streamingText = <String, ValueNotifier<String>>{};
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

  ChatPage get page => _page;

  Iterable<ChatPage> get previousPages => _history ?? const [];

  bool get showingInbox => _page.inbox;

  InboxCard? get activeInboxCard =>
      _page.reply ?? _threadCards[_activeConversationId];

  List<Conversation> get conversations => _conversations;

  ChatController createView() => ChatController._(
    _service,
    _transientUnread,
    _seenPrompts,
    null,
    visibility,
  );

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

  List<PendingChatMessage> get activePendingMessages {
    final id = _activeConversationId;
    return id == null ? const [] : _service.pendingMessages(id);
  }

  String? get composerError => _composerError;

  String? get promptError => _promptError;

  bool get isSyncing => _isSyncing;

  Set<String> get activeTurnConversations => _activeTurnConversations;

  Map<String, FailedTurnState> get failedTurns => _failedTurns;

  bool isConversationWorking(String conversationId) =>
      _activeTurnConversations.contains(conversationId);

  ValueListenable<String>? streamingTextFor(String conversationId) =>
      _streamingText[conversationId];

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

  ValueListenable<String>? get activeStreamingText =>
      _streamingText[_activeConversationId];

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

  void setForeground({required bool active}) {
    _service.setForeground(active: active);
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
    if (showingInbox) return;
    _push(ChatPage._(inbox: true));
  }

  void openInboxCard(InboxCard card) {
    final thread = card.conversationId;
    if (thread != null) {
      openConversation(thread);
      return;
    }
    if (_page.reply?.cardId == card.cardId) return;
    _push(ChatPage._(reply: card));
  }

  void startNewConversation() {
    if (_page._isNew && !_page._hasDraft) {
      if (_composerError != null || _promptError != null) _show(_page);
      return;
    }
    _push(ChatPage._());
  }

  void openConversation(String conversationId) {
    final id = validateConversationId(conversationId);
    if (_activeConversationId == id) return;
    _push(ChatPage._(conversationId: id));
  }

  void _push(ChatPage next) {
    var destination = next;
    final history = _history;
    if (history != null && !next._isNew) {
      final id = next._draftId;
      final index = history.indexWhere(
        (page) => page._draftId == id && page.inbox == next.inbox,
      );
      final previous = index >= 0
          ? history.removeAt(index)
          : _savedDrafts.remove(id);
      if (previous != null) destination = previous;
    }
    history?.add(_page);
    _show(destination);
  }

  void goBack() {
    final history = _history;
    if (history == null || history.isEmpty) return;
    if (_page._draftId case final id? when _page._hasDraft) {
      _savedDrafts[id] = _page;
    }
    final previous = history.removeLast();
    final reply = previous.reply;
    if (reply != null) {
      final card = _inboxCards
          .where((c) => c.cardId == reply.cardId)
          .firstOrNull;
      if (card?.conversationId case final thread?) {
        _show(ChatPage._(conversationId: thread).._restoreDraft(previous));
        return;
      }
    }
    _show(previous);
  }

  Future<void> loadOlderHistory() async {
    final activeId = _activeConversationId;
    if (activeId == null) {
      return;
    }
    await _service.loadOlderHistory(activeId);
  }

  void _show(ChatPage page, {bool reconcileOnOpen = true}) {
    _clearActiveConversationState();
    _page = page;
    final validatedId = page.conversationId;
    if (validatedId == null) {
      notifyListeners();
      return;
    }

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

  Future<Uint8List> downloadAttachment(ChatAttachment attachment) =>
      _service.downloadAttachment(attachment);

  Future<List<OutgoingAttachment>?> takeQueuedMessage(
    PendingChatMessage message,
  ) async {
    final origin = _page;
    if (origin.conversationId != message.conversationId || origin._hasDraft) {
      return null;
    }
    _composerError = null;
    origin.editingQueued = true;
    try {
      final files = await _service.takeQueuedMessage(message);
      origin
        ..draft = message.text
        ..draftAttachments = files;
      return files;
    } on ChatException catch (error) {
      if (origin == _page) _composerError = error.message;
      return null;
    } finally {
      origin.editingQueued = false;
      if (!_isDisposed && origin == _page) notifyListeners();
    }
  }

  Future<bool> submitMessage(
    String rawText, {
    List<OutgoingAttachment> attachments = const [],
  }) async {
    if (showingInbox || _service.connectionSnapshot.isRelayUnreachable) {
      return false;
    }
    final validationError = outgoingMessageValidationError(
      rawText,
      attachments: attachments,
    );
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
        attachments: attachments,
      );
    } else if (!await _startThread(rawText, attachments)) {
      return false;
    }
    if (!_isDisposed) {
      unawaited(_service.flushOutbox(userInitiated: true));
    }
    return true;
  }

  Future<bool> _startThread(
    String rawText,
    List<OutgoingAttachment> attachments,
  ) async {
    final OutboxMessage enqueued;
    final origin = _page;
    final draft = origin.reply;
    try {
      enqueued = await _service.enqueueNewConversation(
        rawText,
        inboxCardId: draft?.cardId,
        attachments: attachments,
      );
    } on InboxReplyUnavailableException {
      if (!_isDisposed && _page == origin) {
        _composerError =
            'This card is no longer available to reply to. '
            'Open the Inbox to see its thread.';
        notifyListeners();
      }
      return false;
    }
    if (!_isDisposed && _page == origin) {
      final history = _history;
      if (origin._isNew && history != null && history.isEmpty) {
        history.add(ChatPage._());
      }
      _show(
        ChatPage._(conversationId: enqueued.conversationId),
        reconcileOnOpen: false,
      );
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
    _history?.clear();
    _savedDrafts.clear();
    _page = ChatPage._();
    _clearActiveConversationState();
    await _service.clearAllLocalData();
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _handleDeletedConversation(String conversationId) {
    _transientUnread.remove(conversationId);
    _seenPrompts.remove(conversationId);
    _savedDrafts.remove(conversationId);
    final history = _history;
    history?.removeWhere((page) => page.conversationId == conversationId);
    if (_activeConversationId != conversationId) {
      notifyListeners();
      return;
    }
    if (history != null && history.isNotEmpty) {
      _page.draft = '';
      _page.draftAttachments = const [];
      goBack();
      return;
    }
    _show(ChatPage._());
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
      outbox: isActiveConversationWorking
          ? [
              for (final item in _activeOutbox)
                if (item.status == OutboxMessageStatus.failed) item,
            ]
          : _activeOutbox,
    );
  }

  void _updateStreamingDrafts(Map<String, StreamingDraft> drafts) {
    var visibilityChanged = false;
    _streamingText.removeWhere((id, text) {
      final draft = drafts[id];
      if (draft != null && draft.text.trimLeft().isNotEmpty) {
        text.value = draft.text;
        return false;
      }
      text.dispose();
      visibilityChanged = true;
      return true;
    });
    for (final draft in drafts.values) {
      if (_streamingText.containsKey(draft.conversationId) ||
          draft.text.trimLeft().isEmpty) {
        continue;
      }
      _streamingText[draft.conversationId] = ValueNotifier(draft.text);
      visibilityChanged = true;
    }
    if (visibilityChanged) notifyListeners();
  }

  void _clearActiveConversationState() {
    _composerError = null;
    _promptError = null;
    unawaited(_activeConversationSub?.cancel());
    unawaited(_activeMessagesSub?.cancel());
    unawaited(_activeOutboxSub?.cancel());
    _activeConversationSub = null;
    _activeMessagesSub = null;
    _activeOutboxSub = null;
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
    unawaited(_pendingSub.cancel());
    unawaited(_activeTurnsSub.cancel());
    unawaited(_stoppingTurnsSub.cancel());
    unawaited(_streamingDraftsSub.cancel());
    for (final text in _streamingText.values) {
      text.dispose();
    }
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
