import 'dart:async';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_conversation_repository.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/domain/attachment_cache.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:meta/meta.dart';

extension StoredMessages on MessageRepository {
  Future<List<ChatMessage>> listByConversation(String id) async =>
      (await watchByConversation(id, limit: 10000).first).messages;
}

typedef PhoneReport = ({
  String requestId,
  PhoneControlError? error,
  String? app,
  String? target,
  String? elements,
  String? detail,
});

@immutable
final class RecordedChatSend {
  const new({
    required this.conversationId,
    required this.clientMessageId,
    required this.text,
    this.inboxCardId,
    this.attachments = const [],
    this.canShowScreen = false,
    this.canControlPhone = false,
    this.fromLive = false,
    this.callContext = const [],
    this.spokenLines = const [],
  });

  final String conversationId;
  final String clientMessageId;
  final String text;
  final bool canShowScreen;
  final bool canControlPhone;
  final bool fromLive;
  final List<SpokenTurn> callContext;
  final List<SpokenLine> spokenLines;
  final int? inboxCardId;
  final List<OutgoingAttachment> attachments;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecordedChatSend &&
          conversationId == other.conversationId &&
          clientMessageId == other.clientMessageId &&
          text == other.text &&
          inboxCardId == other.inboxCardId &&
          canShowScreen == other.canShowScreen &&
          canControlPhone == other.canControlPhone &&
          fromLive == other.fromLive &&
          listsEqual(callContext, other.callContext) &&
          listsEqual(spokenLines, other.spokenLines) &&
          listsEqual(attachments, other.attachments);

  @override
  int get hashCode => Object.hash(
    conversationId,
    clientMessageId,
    text,
    inboxCardId,
    canShowScreen,
    canControlPhone,
    fromLive,
    Object.hashAll(callContext),
    Object.hashAll(spokenLines),
    Object.hashAll(attachments),
  );
}

@immutable
final class RecordedHistoryFetch {
  const new({
    required this.conversationId,
    this.afterId,
    this.beforeId,
    this.limit,
    this.fingerprint,
  });

  final String conversationId;
  final int? afterId;
  final int? beforeId;
  final int? limit;
  final String? fingerprint;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecordedHistoryFetch &&
          conversationId == other.conversationId &&
          afterId == other.afterId &&
          beforeId == other.beforeId &&
          limit == other.limit &&
          fingerprint == other.fingerprint;

  @override
  int get hashCode =>
      Object.hash(conversationId, afterId, beforeId, limit, fingerprint);

  @override
  String toString() =>
      'RecordedHistoryFetch(conversationId: $conversationId, '
      'afterId: $afterId, beforeId: $beforeId, limit: $limit, '
      'fingerprint: $fingerprint)';
}

typedef HistoryFetchHandler = Future<ChatHistoryPage> Function(
  RecordedHistoryFetch request,
);

typedef SendMessageHandler = Future<ChatSendReceipt> Function(
  RecordedChatSend request,
);

final class ScheduledDelayEntry {
  new({required this.delay, required this.callback});

  final Duration delay;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;
}

final class _ManualChatTimerHandle implements ChatTimerHandle {
  const new(this._entry);

  final ScheduledDelayEntry _entry;

  @override
  void cancel() {
    _entry.cancelled = true;
  }
}

final class ManualChatDelayScheduler implements ChatDelayScheduler {
  final List<ScheduledDelayEntry> entries = <ScheduledDelayEntry>[];

  List<ScheduledDelayEntry> get pending => entries
      .where((entry) => !entry.cancelled && !entry.fired)
      .toList(growable: false);

  @override
  ChatTimerHandle schedule(Duration delay, void Function() callback) {
    final entry = ScheduledDelayEntry(delay: delay, callback: callback);
    entries.add(entry);
    return _ManualChatTimerHandle(entry);
  }

  bool fireNext() {
    for (final entry in entries) {
      if (!entry.cancelled && !entry.fired) {
        entry.fired = true;
        entry.callback();
        return true;
      }
    }
    return false;
  }
}

@immutable
final class RecordedChatRename {
  const new({required this.conversationId, required this.title});

  final String conversationId;
  final String title;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecordedChatRename &&
          conversationId == other.conversationId &&
          title == other.title;

  @override
  int get hashCode => Object.hash(conversationId, title);
}

@immutable
final class RecordedPromptResponse {
  new({
    required this.promptId,
    required this.conversationId,
    this.choice,
    List<String>? choices,
    this.provider,
    this.text,
    this.skip = false,
    this.cancel = false,
  }) : choices = choices == null ? null : List<String>.unmodifiable(choices);

  final String promptId;
  final String conversationId;
  final String? choice;
  final List<String>? choices;
  final String? provider;
  final String? text;
  final bool skip;
  final bool cancel;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! RecordedPromptResponse ||
        other.promptId != promptId ||
        other.conversationId != conversationId ||
        other.choice != choice ||
        other.provider != provider ||
        other.text != text ||
        other.skip != skip ||
        other.cancel != cancel ||
        (other.choices == null) != (choices == null)) {
      return false;
    }
    if (choices != null) {
      if (other.choices!.length != choices!.length) {
        return false;
      }
      for (var i = 0; i < choices!.length; i++) {
        if (other.choices![i] != choices![i]) {
          return false;
        }
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    promptId,
    conversationId,
    choice,
    choices == null ? null : Object.hashAll(choices!),
    provider,
    text,
    skip,
    cancel,
  );
}

typedef PromptRespondHandler = Future<ChatRespondReceipt> Function(
  RecordedPromptResponse request,
);

final class FakeChatGatewayClient implements ChatGatewayClient, PushChannel {
  new({
    this.sendError,
    this.connectError,
    this.stopError,
    this.respondError,
    this.syncError,
    this.commandsError,
    this.renameError,
    this.deleteError,
    this.stopResult = true,
    this.deleteResult = true,
    List<ChatConversationSummary>? syncedConversations,
    List<ChatActivePrompt>? syncedPrompts,
    List<InboxCard> syncedInbox = const [],
    List<SlashCommand>? availableCommands,
  }) : syncedConversations = syncedConversations == null
           ? <ChatConversationSummary>[]
           : List<ChatConversationSummary>.of(syncedConversations),
       syncedPrompts = syncedPrompts == null
           ? <ChatActivePrompt>[]
           : List<ChatActivePrompt>.of(syncedPrompts),
       syncedInbox = List<InboxCard>.of(syncedInbox),
       availableCommands = availableCommands == null
           ? <SlashCommand>[]
           : List<SlashCommand>.of(availableCommands);

  ChatException? sendError;
  ChatException? connectError;
  ChatException? stopError;
  ChatException? respondError;
  ChatException? syncError;
  Completer<void>? pendingConnect;
  Completer<ChatSyncSnapshot>? pendingSync;
  Future<ChatSyncSnapshot> Function(int, String?, List<String>, int?)? onSync;
  ChatException? commandsError;
  ChatException? renameError;
  ChatException? searchError;
  FutureOr<MessageMatchPage> Function(String query, int? beforeId)? onSearch;
  final List<(String, int?)> searchQueries = [];
  ChatException? deleteError;
  final refusedDeletions = <String>{};
  Completer<void>? pendingDelete;
  ChatException? historyError;
  HistoryFetchHandler? onFetchHistory;
  SendMessageHandler? onSendMessage;
  PromptRespondHandler? onRespondToPrompt;
  bool stopResult;
  bool deleteResult;
  List<ChatConversationSummary> syncedConversations;
  List<ChatActivePrompt> syncedPrompts;
  List<InboxCard> syncedInbox;
  final pushRequests = <({String fid, String requestId})>[];
  final pushConfirmations =
      <({String fid, String requestId, String challenge})>[];
  int pushClears = 0;
  bool pushAuthorized = false;
  Future<bool>? pendingBegin;
  ChatException? pushError;
  final acknowledgedEventIds = <String>[];
  final unreadEventIds = <String>[];
  final readInboxThroughIds = <int>[];
  final conversationReads = <({String conversationId, int throughId})>[];
  ChatException? readConversationError;
  ChatException? readInboxError;
  List<SlashCommand> availableCommands;
  Completer<ChatStopReceipt>? pendingStopCompleter;
  int fetchCommandsCount = 0;

  final List<RecordedChatSend> sentMessages = <RecordedChatSend>[];
  final List<String> stopRequests = <String>[];
  final cancelledMessageIds = <String>[];
  bool cancelQueuedResult = true;
  Completer<bool>? pendingCancellation;
  final List<RecordedPromptResponse> promptResponses =
      <RecordedPromptResponse>[];
  final List<RecordedChatRename> renameRequests = <RecordedChatRename>[];
  final List<String> deleteRequests = <String>[];
  final List<RecordedHistoryFetch> historyRequests = <RecordedHistoryFetch>[];
  final List<ChatGatewayTarget> connectedTargets = <ChatGatewayTarget>[];
  final List<SyncPosition?> helloSyncPositions = [];
  int syncCount = 0;
  int disconnectCount = 0;
  Completer<void>? disconnectGate;

  final StreamController<ChatGatewayEvent> _eventsController =
      StreamController<ChatGatewayEvent>.broadcast();
  final StreamController<ChatGatewayConnectionState> _connectionController =
      StreamController<ChatGatewayConnectionState>.broadcast();
  ChatGatewayConnectionState _connectionState =
      ChatGatewayConnectionState.disconnected;

  @override
  Stream<ChatGatewayEvent> get events => _eventsController.stream;

  @override
  Stream<ChatGatewayConnectionState> get connectionStates =>
      _connectionController.stream;

  @override
  ChatGatewayConnectionState get connectionState => _connectionState;

  @override
  bool canStartLive = false;

  String? visibleConversation;
  Set<String> previews = const {};
  bool awaitingReply = false;
  String? screenConversation;
  String? tellingConversation;
  bool canControlPhone = false;
  final sharedScreens = <({String requestId, SharedScreen screen})>[];
  final refusedScreens = <({String requestId, ScreenCaptureFailure reason})>[];
  bool screenAccepted = true;
  ChatException? screenError;
  final phoneReports = <PhoneReport>[];
  ChatException? reportError;

  @override
  void setAwaitingReply({required bool awaiting}) => awaitingReply = awaiting;

  int connectionChecks = 0;

  @override
  void checkConnection() => connectionChecks++;

  @override
  void setVisibility({
    required String? conversationId,
    required Set<String> previews,
    String? screenConversationId,
    bool canControlPhone = false,
    String? tellingConversationId,
  }) {
    visibleConversation = conversationId;
    this.previews = previews;
    screenConversation = screenConversationId;
    this.canControlPhone = canControlPhone;
    tellingConversation = tellingConversationId;
  }

  @override
  Future<bool> shareScreen(String requestId, SharedScreen screen) async {
    sharedScreens.add((requestId: requestId, screen: screen));
    if (screenError case final error?) throw error;
    return screenAccepted;
  }

  @override
  Future<bool> refuseScreen(
    String requestId,
    ScreenCaptureFailure reason,
  ) async {
    refusedScreens.add((requestId: requestId, reason: reason));
    if (screenError case final error?) throw error;
    return screenAccepted;
  }

  @override
  Future<bool> reportPhoneAction(String requestId, PhoneActionResult result) =>
      _report((
        requestId: requestId,
        error: null,
        app: result.app,
        target: result.target,
        elements: result.elements,
        detail: null,
      ));

  @override
  Future<bool> reportPhoneFailure(
    String requestId,
    PhoneControlFailure failure,
  ) => _report((
    requestId: requestId,
    error: failure.error,
    app: failure.app,
    target: null,
    elements: failure.elements,
    detail: failure.detail,
  ));

  Future<bool> _report(PhoneReport report) async {
    if (reportError case final error?) throw error;
    phoneReports.add(report);
    return true;
  }

  void emitEvent(ChatGatewayEvent event) {
    if (!_eventsController.isClosed) {
      _eventsController.add(event);
    }
  }

  void emitConnectionState(ChatGatewayConnectionState next) {
    _setState(next);
  }

  @override
  Future<void> connect(
    ChatGatewayTarget target, {
    SyncPosition? syncFrom,
  }) async {
    connectedTargets.add(target);
    helloSyncPositions.add(syncFrom);
    if (pendingConnect case final pending?) await pending.future;
    if (connectError != null) {
      _setState(ChatGatewayConnectionState.disconnected);
      throw connectError!;
    }
    _setState(ChatGatewayConnectionState.connected);
  }

  @override
  PushChannel? pushChannel({
    required String mailboxId,
    required String deviceId,
  }) {
    final target = connectedTargets.lastOrNull;
    if (connectionState != ChatGatewayConnectionState.connected ||
        target?.mailboxId != mailboxId ||
        target?.deviceId != deviceId) {
      return null;
    }
    return this;
  }

  @override
  Future<bool> beginPush({
    required String fid,
    required String requestId,
  }) async {
    pushRequests.add((fid: fid, requestId: requestId));
    if (pushError case final error?) throw error;
    if (pendingBegin case final result?) return await result;
    return pushAuthorized;
  }

  @override
  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  }) async {
    pushConfirmations.add((
      fid: fid,
      requestId: requestId,
      challenge: challenge,
    ));
    if (pushError case final error?) throw error;
    pushAuthorized = true;
  }

  @override
  Future<void> clearPush() async {
    pushClears++;
    pushAuthorized = false;
  }

  final downloads = <String, Uint8List>{};
  final resumedUploads = <String>[];
  ChatException? downloadError;

  final addedLines = <({String conversationId, List<SpokenLine> lines})>[];

  @override
  Future<bool> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
  }) async {
    addedLines.add((conversationId: conversationId, lines: lines));
    return true;
  }

  @override
  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  }) {
    cancelledMessageIds.add(clientMessageId);
    return pendingCancellation?.future ?? Future.syncValue(cancelQueuedResult);
  }

  @override
  Future<String> downloadAttachment(
    ChatAttachment attachment, {
    required int offset,
    required Future<void> Function(Uint8List) write,
  }) async {
    if (downloadError case final error?) throw error;
    final bytes = downloads[attachment.id];
    if (bytes == null) {
      throw const ChatGatewayUnavailableException('Attachment unavailable');
    }
    await write(Uint8List.sublistView(bytes, offset));
    return sha256.convert(bytes).toString();
  }

  @override
  Future<ChatSendReceipt> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String text,
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlPhone = false,
    bool fromLive = false,
    List<SpokenTurn> callContext = const [],
    List<SpokenLine> spokenLines = const [],
    bool resumeUpload = false,
  }) async {
    if (resumeUpload) resumedUploads.add(clientMessageId);
    final recorded = RecordedChatSend(
      attachments: attachments,
      canShowScreen: canShowScreen,
      canControlPhone: canControlPhone,
      fromLive: fromLive,
      callContext: callContext,
      spokenLines: spokenLines,
      inboxCardId: inboxCardId,
      conversationId: conversationId,
      clientMessageId: clientMessageId,
      text: text,
    );
    sentMessages.add(recorded);
    final handler = onSendMessage;
    if (handler != null) {
      return await handler(recorded);
    }
    if (sendError != null) {
      throw sendError!;
    }
    return ChatSendReceipt(
      conversationId: conversationId,
      clientMessageId: clientMessageId,
      deduplicated: false,
    );
  }

  @override
  Future<ChatStopReceipt> stopTurn({required String conversationId}) async {
    stopRequests.add(conversationId);
    final pending = pendingStopCompleter;
    if (pending != null) {
      return await pending.future;
    }
    if (stopError != null) {
      throw stopError!;
    }
    return ChatStopReceipt(conversationId: conversationId, stopped: stopResult);
  }

  @override
  Future<ChatRespondReceipt> respondToPrompt({
    required String promptId,
    required String conversationId,
    String? choice,
    List<String>? choices,
    String? provider,
    String? text,
    bool skip = false,
    bool cancel = false,
  }) async {
    final recorded = RecordedPromptResponse(
      promptId: promptId,
      conversationId: conversationId,
      choice: choice,
      choices: choices,
      provider: provider,
      text: text,
      skip: skip,
      cancel: cancel,
    );
    promptResponses.add(recorded);
    final handler = onRespondToPrompt;
    if (handler != null) {
      return await handler(recorded);
    }
    if (respondError != null) {
      throw respondError!;
    }
    final reason = cancel
        ? ChatPromptCloseReason.cancelled
        : (skip
              ? ChatPromptCloseReason.skipped
              : ChatPromptCloseReason.answered);
    return ChatRespondReceipt(
      promptId: promptId,
      conversationId: conversationId,
      accepted: true,
      reason: reason,
    );
  }

  @override
  Future<List<SlashCommand>> fetchCommands() async {
    fetchCommandsCount += 1;
    if (commandsError != null) {
      throw commandsError!;
    }
    return List<SlashCommand>.unmodifiable(availableCommands);
  }

  @override
  Future<void> acknowledge({
    required String eventId,
    bool isSeen = true,
  }) async {
    (isSeen ? acknowledgedEventIds : unreadEventIds).add(eventId);
  }

  @override
  Future<void> readConversation({
    required String conversationId,
    required int throughId,
  }) async {
    conversationReads.add((
      conversationId: conversationId,
      throughId: throughId,
    ));
    if (readConversationError case final error?) {
      throw error;
    }
  }

  @override
  Future<void> readInbox({required int throughId}) async {
    readInboxThroughIds.add(throughId);
    if (readInboxError case final error?) {
      throw error;
    }
  }

  @override
  Future<ChatSyncSnapshot> sync({
    int inboxRevision = 0,
    String? conversationCursor,
    List<String> knownPromptIds = const [],
    int? continuation,
  }) async {
    syncCount += 1;
    if (onSync case final callback?) {
      return await callback(
        inboxRevision,
        conversationCursor,
        knownPromptIds,
        continuation,
      );
    }
    if (pendingSync case final pending?) {
      return await pending.future;
    }
    if (syncError != null) {
      throw syncError!;
    }
    return ChatSyncSnapshot(
      conversations: syncedConversations,
      prompts: syncedPrompts
          .where((prompt) => !knownPromptIds.contains(prompt.promptId))
          .toList(),
      closedPromptIds: knownPromptIds
          .where((id) => !syncedPrompts.any((prompt) => prompt.promptId == id))
          .toList(),
      inbox: syncedInbox,
    );
  }

  @override
  Future<ChatHistoryPage> fetchHistory({
    required String conversationId,
    int? afterId,
    int? beforeId,
    int? limit,
    String? fingerprint,
  }) async {
    final request = RecordedHistoryFetch(
      conversationId: conversationId,
      afterId: afterId,
      beforeId: beforeId,
      limit: limit,
      fingerprint: fingerprint,
    );
    historyRequests.add(request);
    final handler = onFetchHistory;
    if (handler != null) {
      return await handler(request);
    }
    if (historyError != null) {
      throw historyError!;
    }
    return ChatHistoryPage(
      conversationId: conversationId,
      unchanged: fingerprint != null,
      messages: const [],
      hasMore: false,
      fingerprint: fingerprint ?? 'v1:empty',
    );
  }

  @override
  Future<MessageMatchPage> searchMessages(String query, {int? beforeId}) async {
    searchQueries.add((query, beforeId));
    if (searchError case final error?) throw error;
    return await onSearch?.call(query, beforeId) ??
        (matches: const <MessageMatch>[], hasMore: false);
  }

  @override
  Future<ChatRenameReceipt> renameConversation({
    required String conversationId,
    required String title,
  }) async {
    renameRequests.add(
      RecordedChatRename(conversationId: conversationId, title: title),
    );
    if (renameError != null) {
      throw renameError!;
    }
    return ChatRenameReceipt(
      conversationId: conversationId,
      title: title,
      titleSource: ChatConversationTitleSource.user,
    );
  }

  @override
  Future<ChatDeleteReceipt> deleteConversation({
    required String conversationId,
  }) async {
    deleteRequests.add(conversationId);
    await pendingDelete?.future;
    if (deleteError != null) {
      throw deleteError!;
    }
    if (refusedDeletions.contains(conversationId)) {
      throw const ChatConversationConflictException('Hermes is responding');
    }
    return ChatDeleteReceipt(
      conversationId: conversationId,
      deleted: deleteResult,
    );
  }

  @override
  Future<void> disconnect() async {
    disconnectCount++;
    final gate = disconnectGate;
    if (gate != null) {
      await gate.future;
    }
    _setState(ChatGatewayConnectionState.disconnected);
  }

  Future<void> dispose() async {
    await _eventsController.close();
    await _connectionController.close();
  }

  void _setState(ChatGatewayConnectionState next) {
    _connectionState = next;
    if (!_connectionController.isClosed) {
      _connectionController.add(next);
    }
  }
}

final class SequentialChatIdGenerator implements ChatIdGenerator {
  int _conversationCounter = 0;
  int _messageCounter = 0;

  @override
  String nextConversationId() => 'conv-${++_conversationCounter}';

  @override
  String nextClientMessageId() => 'msg-${++_messageCounter}';
}

final class FixedChatClock implements ChatClock {
  new([DateTime? initial])
    : current = (initial ?? DateTime.utc(2026, 12, 10, 19, 26)).toUtc();

  DateTime current;

  @override
  DateTime now() => current;

  void advance(Duration delta) {
    current = current.add(delta);
  }
}

Future<T> _runInPlace<T>(ApolloDatabase db, DatabaseTask<T> task) => task(db);

final class _UnknownConnectivity implements ChatConnectivity {
  const new();

  @override
  Stream<ChatNetwork> get changes => const Stream.empty();

  @override
  Future<ChatNetwork> check() => Future.syncValue(ChatNetwork.unknown);
}

final class TestChatStack {
  new _({
    required this.db,
    required this.conversations,
    required this.messages,
    required this.outbox,
    required this.localStore,
    required this.gatewayClient,
    required this.idGenerator,
    required this.clock,
    required this.delayScheduler,
    required this.service,
    required this.controller,
  });

  factory create({
    ChatGatewayClient? gateway,
    DateTime? initialTime,
    AttachmentStore? attachmentStore,
    ChatConnectivity connectivity = const _UnknownConnectivity(),
    ChatException? sendError,
    ChatException? connectError,
    List<ChatActivePrompt>? syncedPrompts,
    List<InboxCard> syncedInbox = const [],
    ChatReconnectPolicy reconnectPolicy = const ChatReconnectPolicy(),
    Duration backgroundDisconnectDelay = defaultBackgroundDisconnectDelay,
    int historyPageSize = defaultMessagePageSize,
    DatabaseTaskRunner runInBackground = _runInPlace,
  }) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = ApolloDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final conversations = DriftConversationRepository(db);
    final messages = DriftMessageRepository(
      db,
      runInBackground: runInBackground,
    );
    final outbox = DriftOutboxRepository(db);
    final localStore = DriftChatLocalStore(db);
    final gatewayClient = FakeChatGatewayClient(
      sendError: sendError,
      connectError: connectError,
      syncedPrompts: syncedPrompts,
      syncedInbox: syncedInbox,
    );
    final idGenerator = SequentialChatIdGenerator();
    final clock = FixedChatClock(initialTime);
    final delayScheduler = ManualChatDelayScheduler();
    final service = ChatService(
      conversations: conversations,
      messages: messages,
      outbox: outbox,
      localStore: localStore,
      gatewayClient: gateway ?? gatewayClient,
      attachments: AttachmentCache(
        download: gatewayClient.downloadAttachment,
        sha256: (bytes) async => sha256.convert(bytes).toString(),
        store: attachmentStore,
      ),
      idGenerator: idGenerator,
      clock: clock,
      connectivity: connectivity,
      delayScheduler: delayScheduler,
      reconnectPolicy: reconnectPolicy,
      backgroundDisconnectDelay: backgroundDisconnectDelay,
      historyPageSize: historyPageSize,
    );
    final controller = ChatController(service: service);

    return TestChatStack._(
      db: db,
      conversations: conversations,
      messages: messages,
      outbox: outbox,
      localStore: localStore,
      gatewayClient: gatewayClient,
      idGenerator: idGenerator,
      clock: clock,
      delayScheduler: delayScheduler,
      service: service,
      controller: controller,
    );
  }

  /// The [gateway] takes the place of the fake [gatewayClient].
  static Future<TestChatStack> open({
    ChatGatewayClient? gateway,
    DateTime? initialTime,
    ChatException? sendError,
    ChatException? connectError,
    List<ChatActivePrompt>? syncedPrompts,
    List<InboxCard> syncedInbox = const [],
    ChatReconnectPolicy reconnectPolicy = const ChatReconnectPolicy(),
    Duration backgroundDisconnectDelay = defaultBackgroundDisconnectDelay,
    int historyPageSize = defaultMessagePageSize,
    DatabaseTaskRunner runInBackground = _runInPlace,
  }) async {
    final stack = TestChatStack.create(
      gateway: gateway,
      initialTime: initialTime,
      sendError: sendError,
      connectError: connectError,
      syncedPrompts: syncedPrompts,
      syncedInbox: syncedInbox,
      reconnectPolicy: reconnectPolicy,
      backgroundDisconnectDelay: backgroundDisconnectDelay,
      historyPageSize: historyPageSize,
      runInBackground: runInBackground,
    );

    await stack.db.customSelect('SELECT 1').get();
    return stack;
  }

  final ApolloDatabase db;
  final DriftConversationRepository conversations;
  final DriftMessageRepository messages;
  final DriftOutboxRepository outbox;
  final DriftChatLocalStore localStore;
  final FakeChatGatewayClient gatewayClient;
  final SequentialChatIdGenerator idGenerator;
  final FixedChatClock clock;
  final ManualChatDelayScheduler delayScheduler;
  final ChatService service;
  final ChatController controller;
  bool _controllerDisposed = false;

  void disposeController() {
    if (_controllerDisposed) {
      return;
    }
    _controllerDisposed = true;
    controller.dispose();
  }

  Future<void> dispose() async {
    disposeController();
    await service.dispose();
    await gatewayClient.dispose();
    await db.close();
  }
}
