import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/domain/shared_content.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter/foundation.dart';

final class ShareDraft(
  final ChatController controller,
  SharedContent content,
  final String previousText,
) {
  String? text = content.text;
  final Set<OutgoingAttachment> files = Set<OutgoingAttachment>.identity()
    ..addAll(content.attachments);

  String message(String question) {
    final selection = text;
    if (selection == null) return question;
    if (question.trim().isNotEmpty) return '$question\n\n$selection';
    return selection.startsWith('/') ? 'Shared text\n$selection' : selection;
  }
}

final class ChatPage({
  var String? _conversationId,
  final InboxCard? reply,
  final bool inbox = false,
}) {
  String? get conversationId => _conversationId;

  /// The new chat gets this ID, or joins the chat that already has it.
  String? newConversationId;
  String draft = '';
  ShareDraft? share;
  List<OutgoingAttachment> draftAttachments = const [];

  final submittingText = ValueNotifier<String?>(null);
  final _draftFills = _SignalNotifier();

  /// Reports drafts that were written elsewhere than in the composer.
  Listenable get draftFills => _draftFills;

  void fillDraft(String text, {required List<OutgoingAttachment> attachments}) {
    draft = text;
    draftAttachments = attachments;
    _draftFills.emit();
  }

  bool editingQueued = false;
  bool get _hasDraft =>
      submittingText.value != null ||
      editingQueued ||
      share != null ||
      draft.isNotEmpty ||
      draftAttachments.isNotEmpty;

  void _restoreDraft(ChatPage previous) {
    draft = previous.draft;
    share = previous.share;
    draftAttachments = previous.draftAttachments;
  }

  Object? get _draftId => conversationId ?? reply?.cardId;
  bool get _isNew => _draftId == null && !inbox;
}

final class MessageFocus(final int serverMessageId);

enum _HistoryEnd { older, newer }

final class _ActiveWindow() {
  MessageWindow? _history;
  MessageWindow get history => _history ?? const MessageWindow();
  set history(MessageWindow history) => _history = history;
  bool get isKnown => _history != null;

  /// Whether Hermes has yet to tell if the device lacks messages.
  bool awaitsCheck = false;

  final loading = <_HistoryEnd>{};
  Future<void> lastExtension = Future.value();
}

final class LoadedConversation._(
  final String _id,
  final MessageWindow _window,
  final List<OutboxMessage> _outbox,
);

final class StreamingTextNotifier(super._value, {required var int _generation})
    extends ValueNotifier<String> {
  int get generation => _generation;

  void update(String text, {required int generation}) {
    _generation = generation;
    value = text;
  }
}

final class _SignalNotifier() extends ChangeNotifier {
  void emit() => notifyListeners();
}

final class ChatController._(
  final ChatService _service,
  final Map<String, Notice> _transientUnread,
  final Map<String, String> _seenPrompts,
  final Map<String, MessageWindow> _recentThreads,
  final List<ChatPage>? _history,
  final ChatVisibility visibility,
) extends ChangeNotifier {
  new({required ChatService service})
    : this._(
        service,
        {},
        {},
        {},
        [],
        ChatVisibility(service.setVisibility, hasWindows: isDesktop),
      );

  this {
    _listen(_service.watchInbox(), (cards) {
      final activeId = _activeConversationId;
      final previousCard = _threadCards[activeId];
      _inboxCards = cards;
      _threadCards = {
        for (final card in cards)
          if (card.conversationId case final String id) id: card,
      };
      final nextCard = _threadCards[activeId];
      _notify(list: true, pane: showingInbox || previousCard != nextCard);
    });
    _listen(_service.watchConversations(), (items) {
      _conversations = items;
      final unread = <String>{};
      for (final item in items) {
        if (item.hasUnread) unread.add(item.id);
        final notice = _transientUnread[item.id];
        if (notice != null && notice.isReadThrough(item.lastReadMessageId)) {
          _transientUnread.remove(item.id);
        }
      }
      _unread = unread;
      _joinStartedChat();
      _notify(list: true, pane: _page._isNew);
    });
    _listen(_service.pendingChanges, (id) {
      if (_activeConversationId == id) _notify(pane: true);
    });
    _listen(_service.watchActiveTurnConversations(), (active) {
      final activeId = _activeConversationId;
      final activeChanged =
          _activeTurnConversations.contains(activeId) !=
          active.contains(activeId);
      _activeTurnConversations = active;
      if (activeChanged) {
        _rebuildTimeline();
      }
      _notify(list: true, pane: activeChanged);
    });
    _listen(_service.watchStoppingConversations(), (stopping) {
      final activeId = _activeConversationId;
      final activeChanged =
          _stoppingConversations.contains(activeId) !=
          stopping.contains(activeId);
      _stoppingConversations = stopping;
      _notify(pane: activeChanged);
    });
    _updateStreamingDrafts(_service.streamingDrafts);
    _listen(_service.watchStreamingDrafts(), _updateStreamingDrafts);
    _updateLiveActivitySteps(_service.liveActivitySteps);
    _listen(_service.watchLiveActivitySteps(), _updateLiveActivitySteps);
    _listen(_service.watchOpenPrompts(), (prompts) {
      final previous = _activeOpenPrompts;
      _openPrompts = prompts;
      _seenPrompts.removeWhere(
        (id, promptId) => waitingPromptFor(id)?.promptId != promptId,
      );
      final next = _activeOpenPrompts;
      if (next.firstOrNull?.promptId != previous.firstOrNull?.promptId) {
        _promptError = null;
      }
      _notify(list: true, pane: !listsEqual(next, previous));
    });
    _listen(_service.watchRespondingPromptIds(), (ids) {
      final promptId = activePrompt?.promptId;
      final changed =
          _respondingPromptIds.contains(promptId) != ids.contains(promptId);
      _respondingPromptIds = ids;
      _notify(pane: changed);
    });
    _listen(_service.watchCommands(), (commands) {
      _slashCommands = commands;
      _notify(pane: true);
    });
    _listen(_service.watchFailedTurns(), (failed) {
      final activeId = _activeConversationId;
      final changed = _failedTurns[activeId] != failed[activeId];
      _failedTurns = failed;
      _notify(pane: changed);
    });
    _listen(_service.watchHistoryStates(), (states) {
      final activeId = _activeConversationId;
      final changed = _historyStates[activeId] != states[activeId];
      _historyStates = states;
      _notify(pane: changed);
    });
    _listen(_service.watchRecordedMessages(), _handleRecordedMessage);
    _listen(_service.watchDeletedConversations(), _handleDeletedConversation);
    _listen(_service.watchConnectionSnapshot(), (snapshot) {
      final wasConnected = _connectionSnapshot.isConnected;
      _connectionSnapshot = snapshot;
      _notify(list: true, pane: true);
      if (!wasConnected && snapshot.isConnected) {
        final activeId = _activeConversationId;
        if (activeId != null) unawaited(_checkNewestPage(activeId));
      }
    });
  }

  final _SignalNotifier _conversationListChanges = _SignalNotifier();
  final _SignalNotifier _activePaneChanges = _SignalNotifier();

  Listenable get conversationListChanges => _conversationListChanges;

  Listenable get activePaneChanges => _activePaneChanges;

  void _notify({bool list = false, bool pane = false}) {
    if (_isDisposed) return;
    if (list) _conversationListChanges.emit();
    if (pane) _activePaneChanges.emit();
    notifyListeners();
  }

  final _subscriptions = <StreamSubscription<void>>[];

  void _listen<T>(Stream<T> stream, void Function(T) onData) =>
      _subscriptions.add(stream.listen(onData));

  static const _recentThreadLimit = 10;

  StreamSubscription<Conversation?>? _activeConversationSub;
  StreamSubscription<MessageWindow>? _activeMessagesSub;
  StreamSubscription<List<OutboxMessage>>? _activeOutboxSub;

  List<InboxCard> _inboxCards = const [];
  Map<String, InboxCard> _threadCards = const {};
  final _savedDrafts = <Object, ChatPage>{};
  ChatPage _page = ChatPage();
  List<Conversation> _conversations = const [];
  Set<String> _unread = const {};
  int? _lastVisibleMessage;
  bool _atBottom = false;
  String? get _activeConversationId => _page.conversationId;
  Conversation? _activeConversation;
  _ActiveWindow _window = _ActiveWindow();
  List<ChatMessage> get _activeMessages => _window.history.messages;
  MessageFocus? _pendingFocus;
  MessageFocus? _focus;
  final _readingPlaces = <String, ChatMessage>{};
  List<ChatMessage> _pendingRecordedMessages = const [];
  List<OutboxMessage> _activeOutbox = const [];
  List<ChatTimelineEntry> _activeTimeline = const [];
  Set<String> _activeTurnConversations = _service.activeTurnConversations;
  Set<String> _stoppingConversations = _service.stoppingConversations;
  final _streamingText = <String, StreamingTextNotifier>{};
  final _liveActivitySteps = <String, ValueNotifier<List<ActivityStep>>>{};
  Map<String, List<ChatActivePrompt>> _openPrompts = _service.openPrompts;
  Set<String> _respondingPromptIds = _service.respondingPromptIds;
  List<SlashCommand> _slashCommands = _service.commands;
  Map<String, FailedTurnState> _failedTurns = _service.failedTurns;
  Map<String, ConversationHistoryState> _historyStates = _service.historyStates;
  ChatConnectionSnapshot _connectionSnapshot = _service.connectionSnapshot;
  String? _composerError;
  String? _promptError;
  bool _isSyncing = false;
  bool _isDisposed = false;

  List<InboxCard> get inboxCards => _inboxCards;

  ChatPage get page => _page;

  Iterable<ChatPage> get previousPages => _history ?? const [];

  bool get showingInbox => _page.inbox;

  MessageFocus? get focus => _focus;

  bool get isLocatingFocus => _pendingFocus != null;

  Future<MessageSearchResult> searchMessages(String query) =>
      _service.searchMessages(query);

  Future<MessageSearchResult> searchOlderMessages(
    String query, {
    required List<MessageMatch> shown,
  }) => _service.searchOlderMessages(query, shown: shown);

  InboxCard? get activeInboxCard =>
      _page.reply ?? _threadCards[_activeConversationId];

  List<Conversation> get conversations => _conversations;

  bool knowsConversation(String id) =>
      _conversations.any((conversation) => conversation.id == id);

  bool get conversationsSynced => _service.conversationsSynced;

  Stream<void> get conversationSyncChanges => _service.conversationSyncChanges;

  /// Starts with the chats this one already knows, so its lists never flash
  /// empty. Both remember the threads that either of them showed.
  ChatController createView() =>
      ChatController._(
          _service,
          _transientUnread,
          _seenPrompts,
          _recentThreads,
          null,
          visibility,
        )
        .._conversations = _conversations
        .._unread = _unread
        .._inboxCards = _inboxCards
        .._threadCards = _threadCards;

  Stream<Notice> get notices => _service.watchNotices();

  DeviceRequests get deviceRequests => _service;

  Stream<String> get deletedConversations =>
      _service.watchDeletedConversations();

  bool get atBottom => _atBottom && reachesNewest;

  void setAtBottom(ChatPage page, {required bool atBottom}) {
    if (page != _page || _atBottom == atBottom) return;
    _atBottom = atBottom;
    _notify();
  }

  void receiveNotice(Notice notice, {required bool acknowledge}) {
    if (notice.messageId != null) return;
    if (acknowledge) unawaited(_service.acknowledge(notice.eventId));
    if (notice.isTransient) {
      _transientUnread[notice.conversationId] = notice;
      _notify(list: true);
    }
  }

  bool isConversationUnread(String id) {
    final prompt = waitingPromptFor(id);
    return _unread.contains(id) ||
        _transientUnread.containsKey(id) ||
        (prompt != null && _seenPrompts[id] != prompt.promptId);
  }

  void markVisibleConversationRead() {
    final id = _activeConversationId;
    if (id == null) return;
    if (atBottom && _transientUnread.remove(id) != null) _notify(list: true);
    if (waitingPromptFor(id) case final prompt?) {
      _seenPrompts[id] = prompt.promptId;
    }
    final latest = _activeConversation?.latestMessageId;
    if (!atBottom ||
        latest == null ||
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

  String? get refusedDeviceId => _service.refusedDeviceId;

  ChatVersionMismatch? get versionMismatch => _service.versionMismatch;

  ChatConnectionSnapshot get connectionSnapshot => _connectionSnapshot;

  /// Is already false when a lost connection takes the active turns away, which
  /// [connectionSnapshot] tells a moment later.
  bool get isConnected => _service.connectionSnapshot.isConnected;

  List<PendingChatMessage> get activePendingMessages {
    final id = _activeConversationId;
    return id == null ? const [] : _service.pendingMessages(id);
  }

  /// What Hermes hasn't accepted yet while it works on something else.
  List<OutboxMessage> get activeSendingMessages => [
    for (final item in _activeOutbox)
      if (_waitsOutsideTimeline(item) && !_isAccepted(item.clientMessageId))
        item,
  ];

  bool _waitsOutsideTimeline(OutboxMessage item) =>
      isActiveConversationWorking && item.status != OutboxMessageStatus.failed;

  bool _isAccepted(String clientMessageId) =>
      activePendingMessages.any(
        (message) => message.clientMessageId == clientMessageId,
      ) ||
      _activeTimeline.any(
        (entry) =>
            entry is PersistedMessageEntry &&
            entry.message.clientMessageId == clientMessageId,
      );

  String? get composerError => _composerError;

  String? get promptError => _promptError;

  bool isConversationWorking(String conversationId) =>
      _activeTurnConversations.contains(conversationId);

  ValueListenable<String>? streamingTextFor(String conversationId) =>
      _streamingText[conversationId];

  /// Null while the conversation has no live steps. The steps report their own
  /// changes, which this controller doesn't.
  ValueListenable<List<ActivityStep>>? liveActivityStepsFor(
    String conversationId,
  ) => _liveActivitySteps[conversationId];

  List<SlashCommand> get slashCommands => _slashCommands;

  /// The prompt to answer first.
  ChatActivePrompt? activePromptFor(String conversationId) =>
      _openPrompts[conversationId]?.firstOrNull;

  /// The first prompt that Hermes itself can't go on without.
  ChatActivePrompt? waitingPromptFor(String conversationId) =>
      _openPrompts[conversationId]
          ?.where((prompt) => prompt.kind.isHermesWaiting)
          .firstOrNull;

  bool isPromptOpen(String conversationId, String promptId) =>
      _openPrompts[conversationId]?.any((p) => p.promptId == promptId) ?? false;

  List<ChatActivePrompt> get _activeOpenPrompts =>
      _openPrompts[_activeConversationId] ?? const [];

  ChatActivePrompt? get activePrompt => _activeOpenPrompts.firstOrNull;

  /// How many prompts come after the [activePrompt].
  int get laterPromptCount => math.max(0, _activeOpenPrompts.length - 1);

  bool get isActivePromptResponding =>
      _respondingPromptIds.contains(activePrompt?.promptId);

  bool get isActiveConversationWorking =>
      _activeTurnConversations.contains(_activeConversationId);

  String? get activeTurnMessageId => _activeConversationId == null
      ? null
      : _service.turnMessageIdFor(_activeConversationId!);

  bool get isActiveConversationStopping =>
      _stoppingConversations.contains(_activeConversationId);

  ValueListenable<String>? get activeStreamingText =>
      _streamingText[_activeConversationId];

  ValueListenable<List<ActivityStep>>? get activeLiveActivitySteps =>
      _liveActivitySteps[_activeConversationId];

  FailedTurnState? get activeFailedTurn => _failedTurns[_activeConversationId];

  bool get reachesNewest => !_window.history.hasNewer;

  bool get isLoadingNewerHistory => _window.loading.contains(_HistoryEnd.newer);

  bool get isLoadingOlderHistory => reachesNewest
      ? _historyStates[_activeConversationId]?.isLoadingOlder ?? false
      : _window.loading.contains(_HistoryEnd.older);

  bool get canLoadOlderHistory {
    final activeId = _activeConversationId;
    if (activeId == null) return false;
    if (!reachesNewest) {
      return _window.history.hasOlder && !isLoadingOlderHistory;
    }
    if (_window.history.hasOlder) return true;
    if (!_connectionSnapshot.isConnected) return false;
    final state = _historyStates[activeId];
    if (state == null) {
      return true;
    }
    return !state.isLoadingOlder && state.hasMoreOlder;
  }

  /// Whether the messages of the open conversation are not known yet. Even an
  /// empty conversation stops loading.
  bool get isLoadingMessages =>
      _activeConversationId != null && !_window.isKnown;

  /// Whether the few messages known of the open conversation may only be a part
  /// of it, which Hermes is about to complete.
  bool get isFetchingMessages =>
      _window.awaitsCheck &&
      _activeMessages.length < _service.historyPageSize &&
      !_connectionSnapshot.isUnreachable &&
      _connectionSnapshot.state != ChatGatewayConnectionState.disconnected;

  DateTime now() => _service.now();

  /// Completes once the lists show the chats and cards stored on the device, or
  /// once they can't. The lists report that failure themselves.
  Future<void> loadLists() async {
    try {
      await (
        _service.watchConversations().first,
        _service.watchInbox().first,
      ).wait;
    } on Object {
      return;
    }
  }

  Future<void> attachGateway(ChatGatewayTarget target) {
    return _service.connect(target);
  }

  Future<void> detachGateway() {
    return _service.disconnect();
  }

  void setForeground({required bool active, bool suspendConnection = false}) {
    _service.setForeground(
      active: active,
      suspendConnection: suspendConnection,
    );
  }

  Future<void> reconnectNow() {
    return _service.reconnectNow();
  }

  Future<String?> syncConversations() async {
    if (_isSyncing) {
      return null;
    }
    _isSyncing = true;
    try {
      await _service.syncConversations();
      return null;
    } on ChatException catch (error) {
      return error.message;
    } finally {
      _isSyncing = false;
    }
  }

  Future<String?> renameConversation({
    required String conversationId,
    required String rawTitle,
  }) async {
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

  /// Returns the conversations that couldn't be deleted.
  Future<Set<String>> deleteConversations(Set<String> conversationIds) async {
    // Deleting the open chat goes back to the previous one, so it comes last,
    // when only chats that stay are left.
    final active = _activeConversationId;
    final ordered = [
      ...conversationIds.where((id) => id != active),
      if (conversationIds.contains(active)) active!,
    ];
    final failed = <String>{};
    for (final id in ordered) {
      try {
        await _service.deleteConversation(id);
      } on ChatException {
        failed.add(id);
      }
    }
    return failed;
  }

  Future<void> markInboxRead(int throughId) =>
      _service.markInboxRead(throughId);

  void openInbox() {
    if (showingInbox) return;
    _push(ChatPage(inbox: true));
  }

  void openInboxCard(InboxCard card) {
    final thread = card.conversationId;
    if (thread != null) {
      openConversation(thread);
      return;
    }
    if (_page.reply?.cardId == card.cardId) return;
    _push(ChatPage(reply: card));
  }

  /// Hermes will know the new chat by [id], if it has one already.
  void startNewConversation({String? id}) {
    final isSame = _page.newConversationId == id;
    if (_page._isNew && isSame && id != null) return;
    if (_page._isNew && !_page._hasDraft) {
      _page.newConversationId = id;
      if (_composerError != null || _promptError != null) _show(_page);
      if (!isSame) _notify(pane: true);
      return;
    }
    _push(ChatPage()..newConversationId = id);
  }

  void openConversation(String conversationId, {int? messageId}) {
    final id = validateConversationId(conversationId);
    if (_activeConversationId != id) _push(ChatPage(conversationId: id));
    if (messageId != null) {
      unawaited(_focusMessage(id, messageId));
    } else if (!reachesNewest) {
      unawaited(jumpToNewest());
    }
  }

  Future<void> _focusMessage(String conversationId, int messageId) async {
    final focus = MessageFocus(messageId);
    if (_activeMessages.any((item) => item.serverMessageId == messageId)) {
      _pendingFocus = null;
      _focus = focus;
      _window = _ActiveWindow()..history = _window.history;
      if (reachesNewest) {
        _watchMessages(
          conversationId,
          reachingBackTo: _activeMessages.firstWhere(
            (item) => item.serverMessageId != null,
          ),
        );
      }
      _notify(pane: true);
      return;
    }
    if (!reachesNewest) _show(_page, reconcileOnOpen: false);
    _pendingFocus = focus;
    _focus = null;
    _notify(pane: true);
    final opened = await _service.openWindowAround(conversationId, messageId);
    if (_pendingFocus != focus) return;
    _pendingFocus = null;
    if (opened != null) {
      _focus = focus;
      _window = _ActiveWindow();
      _showHistory(conversationId, opened);
    }
    _notify(pane: true);
  }

  void _showHistory(String conversationId, MessageWindow history) {
    _window.history = history;
    if (history.hasNewer) {
      unawaited(_activeMessagesSub?.cancel());
      _activeMessagesSub = null;
      _pendingRecordedMessages = const [];
    } else {
      _watchMessages(conversationId, reachingBackTo: history.messages.first);
      unawaited(_service.reconcileConversationOnOpen(conversationId));
      _prunePendingRecordedMessages();
    }
    _rebuildTimeline();
  }

  Map<String, ChatPage> get drafts => {
    for (final page in [..._savedDrafts.values, ...previousPages, _page])
      if (page.conversationId case final id? when page._hasDraft) id: page,
  };

  String? _shareError(String? id, List<OutgoingAttachment> files) {
    if (id == null) return null;
    final target = drafts[id];
    if (target == null) return null;
    if (target.share != null ||
        target.editingQueued ||
        target.submittingText.value != null) {
      return 'Finish the other draft first.';
    }
    return outgoingAttachmentValidationError([
      ...target.draftAttachments,
      ...files,
    ]);
  }

  void routeSharedContent(SharedContent content) {
    if (content.isEmpty) return;
    final id = content.useCurrent
        ? activeConversationId
        : content.conversationId;
    final error = _shareError(id, content.attachments);
    if (id == null || error != null) {
      startNewConversation();
    } else {
      openConversation(id);
    }
    _composerError = error == null ? null : '$error Opened a new draft.';
    _page.share = ShareDraft(this, content, _page.draft);
    if (content.question.isNotEmpty) {
      _page.draft = [
        _page.draft,
        content.question,
      ].where((part) => part.isNotEmpty).join('\n');
    }
    if (content.attachments.isNotEmpty) {
      _page.draftAttachments = [
        ..._page.draftAttachments,
        ...content.attachments,
      ];
    }
    _notify(pane: true);
  }

  String? moveShare(ChatPage from, String? id) {
    final share = from.share;
    if (_page != from || share == null || id == activeConversationId) {
      return null;
    }
    if (id != null && !conversations.any((c) => c.id == id)) {
      return 'This conversation is no longer available.';
    }
    final files = from.draftAttachments.where(share.files.contains).toList();
    final error = _shareError(id, files);
    if (error != null) return error;
    final prefix = share.previousText;
    final moveText = prefix.isEmpty || from.draft.startsWith('$prefix\n');
    final question = moveText
        ? from.draft.substring(prefix.isEmpty ? 0 : prefix.length + 1)
        : '';
    if (moveText) from.draft = prefix;
    from.share = null;
    from.draftAttachments = from.draftAttachments
        .where((f) => !share.files.contains(f))
        .toList();
    routeSharedContent(
      SharedContent(
        text: share.text,
        question: question,
        conversationId: id,
        attachments: files,
      ),
    );
    return null;
  }

  Future<LoadedConversation> loadConversation(String conversationId) async {
    final (window, outbox) = await (
      _service.watchMessages(conversationId).first,
      _service.watchOutbox(conversationId).first,
    ).wait;
    return LoadedConversation._(conversationId, window, outbox);
  }

  void openLoadedConversation(LoadedConversation conversation) {
    if (_activeConversationId == conversation._id) return;
    _push(ChatPage(conversationId: conversation._id), loaded: conversation);
  }

  void _push(ChatPage next, {LoadedConversation? loaded}) {
    var destination = next;
    final history = _history;
    if (!next._isNew) {
      final id = next._draftId;
      final index = history?.indexWhere(
        (page) => page._draftId == id && page.inbox == next.inbox,
      );
      final previous = index != null && index >= 0
          ? history!.removeAt(index)
          : _savedDrafts.remove(id);
      if (previous != null) destination = previous;
    }
    if (history != null) {
      history.add(_page);
    } else if (_page._draftId case final id? when _page._hasDraft) {
      _savedDrafts[id] = _page;
    }
    _show(destination, loaded: loaded);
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
        _show(ChatPage(conversationId: thread).._restoreDraft(previous));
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
    if (!reachesNewest) return await _extend(activeId, _HistoryEnd.older);
    if (_window.history.hasOlder && _window.loading.add(_HistoryEnd.older)) {
      _watchMessages(
        activeId,
        atLeast: _activeMessages.length + _service.historyPageSize,
      );
    }
    await _service.loadOlderHistory(activeId);
  }

  Future<void> loadNewerHistory() async {
    final activeId = _activeConversationId;
    if (activeId == null || reachesNewest) return;
    await _extend(activeId, _HistoryEnd.newer);
  }

  Future<void> _extend(String conversationId, _HistoryEnd end) async {
    final window = _window;
    if (!window.loading.add(end)) return;
    _notify(pane: true);
    await (window.lastExtension = window.lastExtension.then(
      (_) => _loadPage(conversationId, window, end),
    ));
  }

  Future<void> _loadPage(
    String conversationId,
    _ActiveWindow window,
    _HistoryEnd end,
  ) async {
    if (_window != window) return;
    final shown = window.history;
    final extended = !shown.hasNewer
        ? shown
        : await switch (end) {
            _HistoryEnd.older => _service.extendOlder(conversationId, shown),
            _HistoryEnd.newer => _service.extendNewer(conversationId, shown),
          };
    if (_window != window) return;
    window.loading.remove(end);
    if (!identical(extended, shown)) _showHistory(conversationId, extended);
    _notify(pane: true);
  }

  Future<void> jumpToNewest() async {
    final activeId = _activeConversationId;
    if (activeId == null) return;
    if (reachesNewest) {
      if (_pendingFocus == null) return;
      _pendingFocus = null;
      _notify(pane: true);
      return;
    }
    final window = _window;
    final newest = await loadConversation(activeId);
    if (_window != window) return;
    _show(_page, loaded: newest);
  }

  Future<void> _checkNewestPage(String conversationId) async {
    final window = _window;
    try {
      await _service.reconcileConversationOnOpen(conversationId);
    } finally {
      if (!_isDisposed &&
          _window == window &&
          window.awaitsCheck &&
          isConnected) {
        // The messages from before the check may still be on their way here.
        _watchMessages(
          conversationId,
          reachingBackTo: _activeMessages
              .where((message) => message.serverMessageId != null)
              .firstOrNull,
          isChecked: true,
        );
      }
    }
  }

  void _watchMessages(
    String conversationId, {
    int atLeast = 0,
    ChatMessage? reachingBackTo,
    bool isChecked = false,
  }) {
    unawaited(_activeMessagesSub?.cancel());
    _activeMessagesSub = _service
        .watchMessages(
          conversationId,
          atLeast: atLeast,
          reachingBackTo: reachingBackTo,
        )
        .listen((history) {
          _window
            ..history = history
            ..loading.remove(_HistoryEnd.older);
          if (isChecked) _window.awaitsCheck = false;
          _rememberActiveThread();
          _prunePendingRecordedMessages();
          _rebuildTimeline();
          _notify(pane: true);
        });
  }

  void _rememberActiveThread() {
    final activeId = _activeConversationId;
    if (activeId == null || _activeMessages.isEmpty) return;
    if (!reachesNewest) {
      _forgetThread(activeId);
      return;
    }
    final beyondNewestPage = _activeMessages.length - _service.historyPageSize;
    final window = _atBottom && beyondNewestPage > 0
        ? MessageWindow(
            messages: _activeMessages.sublist(beyondNewestPage),
            hasOlder: true,
          )
        : _window.history;
    final place = _atBottom
        ? null
        : window.messages
              .where((message) => message.serverMessageId != null)
              .firstOrNull;
    if (place == null) {
      _readingPlaces.remove(activeId);
    } else {
      _readingPlaces[activeId] = place;
    }
    _recentThreads
      ..remove(activeId)
      ..[activeId] = window;
    if (_recentThreads.length > _recentThreadLimit) {
      _recentThreads.remove(_recentThreads.keys.first);
    }
  }

  /// Null when another view left it without the messages down from
  /// [reachingBackTo].
  MessageWindow? _recentThread(
    String conversationId, {
    required ChatMessage? reachingBackTo,
  }) {
    final recent = _recentThreads[conversationId];
    return recent != null &&
            (reachingBackTo == null ||
                recent.messages.any(reachingBackTo.isSameMessageAs))
        ? recent
        : null;
  }

  void _forgetThread(String conversationId) {
    _recentThreads.remove(conversationId);
    _readingPlaces.remove(conversationId);
  }

  void _show(
    ChatPage page, {
    bool reconcileOnOpen = true,
    LoadedConversation? loaded,
  }) {
    _rememberActiveThread();
    _clearActiveConversationState();
    _page = page;
    final validatedId = page.conversationId;
    if (validatedId == null) {
      _notify(list: true, pane: true);
      return;
    }

    _activeConversation = _conversations
        .where((conversation) => conversation.id == validatedId)
        .firstOrNull;
    if (loaded != null) _activeOutbox = loaded._outbox;
    final place = _readingPlaces[validatedId];
    if (_recentThread(validatedId, reachingBackTo: place) ?? loaded?._window
        case final shown?) {
      _window.history = shown;
      _rebuildTimeline();
    } else {
      _window.awaitsCheck =
          reconcileOnOpen &&
          !(_historyStates[validatedId]?.hasVerifiedNewestPage ?? false);
    }
    _activeConversationSub = _service.watchConversation(validatedId).listen((
      conversation,
    ) {
      _activeConversation = conversation;
      _notify(pane: true);
    });
    _watchMessages(validatedId, reachingBackTo: place);
    _activeOutboxSub = _service.watchOutbox(validatedId).listen((outbox) {
      _activeOutbox = outbox;
      _rebuildTimeline();
      _notify(pane: true);
    });

    _notify(list: true, pane: true);
    if (reconcileOnOpen) unawaited(_checkNewestPage(validatedId));
  }

  Future<List<ActivityStep>> loadActivitySteps(ChatMessage message) =>
      _service.loadActivitySteps(message);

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
      if (!_isDisposed && origin == _page) _notify(pane: true);
    }
  }

  Future<bool> submitMessage(
    String rawText, {
    List<OutgoingAttachment> attachments = const [],
  }) async => await enqueueMessage(rawText, attachments: attachments) != null;

  /// Returns the client message ID, or null when the message can't be sent.
  Future<String?> enqueueMessage(
    String rawText, {
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlAndroid = false,
  }) async {
    if (showingInbox || _service.connectionSnapshot.isRelayUnreachable) {
      return null;
    }
    final validationError = outgoingMessageValidationError(
      rawText,
      attachments: attachments,
    );
    if (validationError != null) {
      _composerError = validationError;
      _notify(pane: true);
      return null;
    }

    _composerError = null;
    final String? clientMessageId;
    final currentId = _activeConversationId;
    if (currentId != null) {
      await jumpToNewest();
      final enqueued = await _service.enqueueMessage(
        conversationId: currentId,
        rawText: rawText,
        attachments: attachments,
        canShowScreen: canShowScreen,
        canControlAndroid: canControlAndroid,
      );
      clientMessageId = enqueued.clientMessageId;
    } else {
      clientMessageId = await _startThread(
        rawText,
        attachments,
        canShowScreen: canShowScreen,
        canControlAndroid: canControlAndroid,
      );
      if (clientMessageId == null) return null;
    }
    if (!_isDisposed) {
      unawaited(_service.flushOutbox(userInitiated: true));
    }

    return clientMessageId;
  }

  Future<String?> _startThread(
    String rawText,
    List<OutgoingAttachment> attachments, {
    required bool canShowScreen,
    required bool canControlAndroid,
  }) async {
    final OutboxMessage enqueued;
    final origin = _page;
    final draft = origin.reply;
    try {
      enqueued = await _service.enqueueNewConversation(
        rawText,
        conversationId: origin.newConversationId,
        inboxCardId: draft?.cardId,
        attachments: attachments,
        canShowScreen: canShowScreen,
        canControlAndroid: canControlAndroid,
      );
    } on InboxReplyUnavailableException {
      if (!_isDisposed && _page == origin) {
        _composerError =
            'This card is no longer available to reply to. '
            'Open the Inbox to see its thread.';
        _notify(pane: true);
      }
      return null;
    }
    if (!_isDisposed && _page == origin && origin.conversationId == null) {
      _keepNewChatBehind(origin);
      final thread = ChatPage(conversationId: enqueued.conversationId)
        .._restoreDraft(origin);
      _show(thread, reconcileOnOpen: false);
    }
    return enqueued.clientMessageId;
  }

  void _keepNewChatBehind(ChatPage page) {
    final history = _history;
    if (page._isNew && history != null && history.isEmpty) {
      history.add(ChatPage());
    }
  }

  /// What the user is typing stays where it is.
  void _joinStartedChat() {
    final id = _page.newConversationId;
    if (id == null || !_page._isNew || !knowsConversation(id)) return;
    _keepNewChatBehind(_page);
    _show(_page.._conversationId = id, reconcileOnOpen: false);
  }

  Future<void> retryOutboxMessage(String clientMessageId) async {
    if (_service.connectionSnapshot.isRelayUnreachable) return;
    _clearComposerError();
    await _service.retryOutboxMessage(clientMessageId);
  }

  void _clearComposerError() {
    if (_composerError == null) return;
    _composerError = null;
    _notify(pane: true);
  }

  Future<void> retryActiveFailedTurn() async {
    final activeId = _activeConversationId;
    if (activeId == null || _service.connectionSnapshot.isRelayUnreachable) {
      return;
    }
    _clearComposerError();
    await _service.retryFailedTurn(activeId);
  }

  Future<bool> stopActiveTurn() async {
    final activeId = _activeConversationId;
    if (activeId == null || _service.connectionSnapshot.isUnreachable) {
      return false;
    }
    _clearComposerError();
    try {
      return await _service.stopTurn(activeId);
    } on ChatException catch (error) {
      if (!_isDisposed) {
        _composerError = error.message;
        _notify(pane: true);
      }
      return false;
    }
  }

  Future<bool> respondToPrompt(
    String promptId,
    ChatPromptResponse response,
  ) async {
    if (_service.connectionSnapshot.isUnreachable) return false;
    if (_promptError != null) {
      _promptError = null;
      _notify(pane: true);
    }
    try {
      return await _service.respondToPrompt(
        promptId: promptId,
        response: response,
      );
    } on ChatException catch (error) {
      if (!_isDisposed && activePrompt?.promptId == promptId) {
        _promptError = error.message;
        _notify(pane: true);
      }
      return false;
    }
  }

  Future<void> clearLocalData() async {
    _transientUnread.clear();
    _seenPrompts.clear();
    _history?.clear();
    _savedDrafts.clear();
    _recentThreads.clear();
    _readingPlaces.clear();
    _page = ChatPage();
    _clearActiveConversationState();
    await _service.clearAllLocalData();
    _notify(list: true, pane: true);
  }

  void _handleDeletedConversation(String conversationId) {
    _transientUnread.remove(conversationId);
    _seenPrompts.remove(conversationId);
    _savedDrafts.remove(conversationId);
    final history = _history;
    history?.removeWhere((page) => page.conversationId == conversationId);
    if (_activeConversationId != conversationId) {
      _forgetThread(conversationId);
      _notify(list: true);
      return;
    }
    if (history != null && history.isNotEmpty) {
      _page.draft = '';
      _page.share = null;
      _page.draftAttachments = const [];
      goBack();
    } else {
      _show(ChatPage());
    }
    _forgetThread(conversationId);
  }

  void _handleRecordedMessage(ChatMessage recorded) {
    if (recorded.conversationId != _activeConversationId ||
        !reachesNewest ||
        _activeMessages.any(recorded.isSameMessageAs)) {
      return;
    }
    _pendingRecordedMessages = [
      for (final existing in _pendingRecordedMessages)
        if (!existing.isSameMessageAs(recorded)) existing,
      recorded,
    ];
    _rebuildTimeline();
    _notify(pane: true);
  }

  void _prunePendingRecordedMessages() {
    if (_pendingRecordedMessages.isEmpty) {
      return;
    }
    _pendingRecordedMessages = [
      for (final pending in _pendingRecordedMessages)
        if (!_activeMessages.any(pending.isSameMessageAs)) pending,
    ];
  }

  void _rebuildTimeline() {
    final messages = _pendingRecordedMessages.isEmpty
        ? _activeMessages
        : <ChatMessage>[..._activeMessages, ..._pendingRecordedMessages];
    _activeTimeline = mergeConversationTimeline(
      messages: messages,
      outbox: [
        if (reachesNewest)
          for (final item in _activeOutbox)
            if (!_waitsOutsideTimeline(item)) item,
      ],
    );
  }

  void _updateStreamingDrafts(Map<String, String> drafts) {
    final wasStreaming = activeStreamingText != null;
    bool isShown(String id) =>
        drafts.containsKey(id) && _service.hasVisibleStreamingDraft(id);
    var changed = false;
    _streamingText.removeWhere((id, text) {
      if (isShown(id)) return false;
      text.dispose();
      changed = true;
      return true;
    });
    for (final MapEntry(key: id, value: draft) in drafts.entries) {
      if (!isShown(id)) continue;
      final generation = _service.streamingDraftGeneration(id);
      if (_streamingText[id] case final text?) {
        text.update(draft, generation: generation);
      } else {
        _streamingText[id] = StreamingTextNotifier(
          draft,
          generation: generation,
        );
        changed = true;
      }
    }
    if (!changed) return;
    _notify(list: true, pane: wasStreaming != (activeStreamingText != null));
  }

  void _updateLiveActivitySteps(Map<String, List<ActivityStep>> next) {
    final previousCount = activeLiveActivitySteps?.value.length;
    var changed = false;
    _liveActivitySteps.removeWhere((id, live) {
      if (next.containsKey(id)) return false;
      live.dispose();
      changed = true;
      return true;
    });
    for (final MapEntry(key: id, value: steps) in next.entries) {
      if (_liveActivitySteps[id] case final live?) {
        live.value = steps;
      } else {
        _liveActivitySteps[id] = ValueNotifier(steps);
        changed = true;
      }
    }
    // The pane holds the reading position when an open activity grows.
    final resized = activeLiveActivitySteps?.value.length != previousCount;
    if (changed || resized) _notify(list: changed, pane: resized);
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
    _atBottom = false;
    _activeConversation = null;
    _window = _ActiveWindow();
    _pendingFocus = null;
    _focus = null;
    _pendingRecordedMessages = const [];
    _activeOutbox = const [];
    _activeTimeline = const [];
  }

  @override
  void dispose() {
    _isDisposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    for (final text in _streamingText.values) {
      text.dispose();
    }
    for (final steps in _liveActivitySteps.values) {
      steps.dispose();
    }

    _clearActiveConversationState();
    _conversationListChanges.dispose();
    _activePaneChanges.dispose();
    super.dispose();
  }
}
