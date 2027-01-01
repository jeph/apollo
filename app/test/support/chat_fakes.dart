import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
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
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta/meta.dart';

extension StoredMessages on MessageRepository {
  Future<List<ChatMessage>> listByConversation(String id) async =>
      (await watchByConversation(id, limit: 10000).first).messages;
}

extension SavedConversations on ApolloDatabase {
  Future<void> saveConversation(Conversation conversation) async {
    await into(conversationsTable).insertOnConflictUpdate(
      ConversationsTableCompanion.insert(
        id: conversation.id,
        title: Value(conversation.title),
        emoji: Value.absentIfNull(conversation.emoji),
        latestMessageId: Value(conversation.latestMessageId),
        lastReadMessageId: Value(conversation.lastReadMessageId),
        latestMessagePreview: Value(conversation.latestMessagePreview),
        updatedAtMs: conversation.updatedAt.millisecondsSinceEpoch,
      ),
    );
  }
}

ChatGatewayTarget testGatewayTarget() => ChatGatewayTarget(
  relayUri: Uri.parse('wss://relay.example.com'),
  mailboxId: 'mailbox-1',
  deviceId: 'device-1',
  deviceSecret: Uint8List(32),
  pluginPublicKey: Uint8List(32),
);

typedef AndroidReport = ({
  String requestId,
  AndroidControlError? error,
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
    this.canControlAndroid = false,
    this.fromLive = false,
    this.wasTyped = false,
    this.callContext = const [],
    this.spokenLines = const [],
  });

  final String conversationId;
  final String clientMessageId;
  final String text;
  final bool canShowScreen;
  final bool canControlAndroid;
  final bool fromLive;
  final bool wasTyped;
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
          canControlAndroid == other.canControlAndroid &&
          fromLive == other.fromLive &&
          wasTyped == other.wasTyped &&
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
    canControlAndroid,
    fromLive,
    wasTyped,
    Object.hashAll(callContext),
    Object.hashAll(spokenLines),
    Object.hashAll(attachments),
  );
}

typedef RecordedHistoryFetch = ({
  String conversationId,
  int? afterId,
  int? beforeId,
  int limit,
  String? fingerprint,
});

typedef HistoryFetchHandler = Future<ChatHistoryPage> Function(
  RecordedHistoryFetch request,
);

typedef SendMessageHandler = Future<ChatSendReceipt> Function(
  RecordedChatSend request,
);

final class ManualTimer(final Duration delay, final void Function() callback)
    implements Timer {
  @override
  bool isActive = true;

  @override
  int get tick => 0;

  @override
  void cancel() => isActive = false;

  void fire() {
    isActive = false;
    callback();
  }
}

final class ManualChatDelayScheduler {
  final _timers = <ManualTimer>[];

  List<ManualTimer> get pending => [
    for (final timer in _timers)
      if (timer.isActive) timer,
  ];

  Timer startTimer(Duration delay, void Function() callback) {
    final timer = ManualTimer(delay, callback);
    _timers.add(timer);
    return timer;
  }

  bool fireNext() {
    final next = pending.firstOrNull;
    if (next == null) return false;
    next.fire();
    return true;
  }
}

typedef RecordedChatRename = ({String conversationId, String title});

typedef RecordedPromptResponse = ({
  String promptId,
  String conversationId,
  ChatPromptResponse response,
});

typedef PromptRespondHandler = Future<void> Function(
  RecordedPromptResponse request,
);

final class FakeChatGatewayClient implements ChatGatewayClient, PushChannel {
  new({
    this.sendError,
    this.connectError,
    List<ChatActivePrompt>? syncedPrompts,
    List<InboxCard> syncedInbox = const [],
  }) : syncedPrompts = syncedPrompts == null
           ? <ChatActivePrompt>[]
           : List<ChatActivePrompt>.of(syncedPrompts),
       syncedInbox = List<InboxCard>.of(syncedInbox);

  ChatException? sendError;
  ChatException? connectError;
  ChatException? stopError;
  ChatException? respondError;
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
  bool stopResult = true;
  List<Conversation> syncedConversations = [];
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
  List<SlashCommand> availableCommands = [];
  Completer<bool>? pendingStopCompleter;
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

  Set<String> visibleConversations = {};
  Set<String> previews = const {};
  bool awaitingReply = false;
  String? screenConversation;
  bool canControlAndroid = false;
  final sharedScreens = <({String requestId, SharedScreen screen})>[];
  final refusedScreens = <({String requestId, ScreenCaptureFailure reason})>[];
  ChatException? screenError;
  final androidReports = <AndroidReport>[];
  ChatException? reportError;

  @override
  void setAwaitingReply({required bool awaiting}) => awaitingReply = awaiting;

  int connectionChecks = 0;

  @override
  void checkConnection() => connectionChecks++;

  @override
  void setVisibility(VisibleChats visible) {
    visibleConversations = visible.conversationIds;
    previews = visible.previews;
    screenConversation = visible.screenConversationId;
    canControlAndroid = visible.canControlAndroid;
  }

  @override
  Future<void> shareScreen(String requestId, SharedScreen screen) async {
    sharedScreens.add((requestId: requestId, screen: screen));
    if (screenError case final error?) throw error;
  }

  @override
  Future<void> refuseScreen(
    String requestId,
    ScreenCaptureFailure reason,
  ) async {
    refusedScreens.add((requestId: requestId, reason: reason));
    if (screenError case final error?) throw error;
  }

  @override
  Future<void> reportAndroidAction(
    String requestId,
    AndroidActionResult result,
  ) => _report((
    requestId: requestId,
    error: null,
    app: result.app,
    target: result.target,
    elements: result.elements,
    detail: null,
  ));

  @override
  Future<void> reportAndroidFailure(
    String requestId,
    AndroidControlFailure failure,
  ) => _report((
    requestId: requestId,
    error: failure.error,
    app: failure.app,
    target: null,
    elements: failure.elements,
    detail: failure.detail,
  ));

  Future<void> _report(AndroidReport report) async {
    if (reportError case final error?) throw error;
    androidReports.add(report);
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

  final addedLines =
      <
        ({
          String conversationId,
          List<SpokenLine> lines,
          String? clientMessageId,
        })
      >[];

  /// What Hermes answers to the next [addSpokenLines].
  int? addedMessageId;
  ChatException? addError;
  Completer<void>? pendingAddedLines;

  @override
  Future<int?> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
    String? clientMessageId,
  }) async {
    addedLines.add((
      conversationId: conversationId,
      lines: lines,
      clientMessageId: clientMessageId,
    ));
    await pendingAddedLines?.future;
    if (addError case final error?) throw error;
    return addedMessageId;
  }

  @override
  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  }) {
    cancelledMessageIds.add(clientMessageId);
    return pendingCancellation?.future ?? Future.syncValue(cancelQueuedResult);
  }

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
  Future<ChatSendReceipt> sendMessage(OutboxMessage message) async {
    if (message.attemptCount > 0) resumedUploads.add(message.clientMessageId);
    final recorded = RecordedChatSend(
      attachments: message.attachments,
      canShowScreen: message.canShowScreen,
      canControlAndroid: message.canControlAndroid,
      fromLive: message.fromLive,
      wasTyped: message.wasTyped,
      callContext: message.callContext,
      spokenLines: message.spokenLines,
      inboxCardId: message.inboxCardId,
      conversationId: message.conversationId,
      clientMessageId: message.clientMessageId,
      text: message.text,
    );
    sentMessages.add(recorded);
    final handler = onSendMessage;
    if (handler != null) {
      return await handler(recorded);
    }
    if (sendError != null) {
      throw sendError!;
    }
    return ChatSendReceipt(deduplicated: false);
  }

  @override
  Future<bool> stopTurn({required String conversationId}) async {
    stopRequests.add(conversationId);
    final pending = pendingStopCompleter;
    if (pending != null) {
      return await pending.future;
    }
    if (stopError != null) {
      throw stopError!;
    }
    return stopResult;
  }

  @override
  Future<void> respondToPrompt({
    required String promptId,
    required String conversationId,
    required ChatPromptResponse response,
  }) async {
    final recorded = (
      promptId: promptId,
      conversationId: conversationId,
      response: response,
    );
    promptResponses.add(recorded);
    final handler = onRespondToPrompt;
    if (handler != null) {
      await handler(recorded);
      return;
    }
    if (respondError != null) {
      throw respondError!;
    }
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
    return syncSnapshot(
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
    required int limit,
    int? afterId,
    int? beforeId,
    String? fingerprint,
  }) async {
    final request = (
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
      unchanged: fingerprint != null,
      messages: const [],
      hasMore: false,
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
  Future<String> renameConversation({
    required String conversationId,
    required String title,
  }) async {
    renameRequests.add((conversationId: conversationId, title: title));
    if (renameError != null) {
      throw renameError!;
    }
    return title;
  }

  @override
  Future<void> deleteConversation({required String conversationId}) async {
    deleteRequests.add(conversationId);
    await pendingDelete?.future;
    if (deleteError != null) {
      throw deleteError!;
    }
    if (refusedDeletions.contains(conversationId)) {
      throw const ChatConversationConflictException('Hermes is responding');
    }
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

final class FixedChatClock {
  new([DateTime? initial])
    : current = (initial ?? DateTime.utc(2026, 12, 10, 19, 26)).toUtc();

  DateTime current;

  DateTime now() => current;

  void advance(Duration delta) {
    current = current.add(delta);
  }
}

ChatSyncSnapshot syncSnapshot({
  List<Conversation> conversations = const [],
  String conversationCursor = 'epoch:1',
  int inboxRevision = 0,
  bool resetConversations = true,
  int? continuation,
  List<String> deletedConversationIds = const [],
  List<String> closedPromptIds = const [],
  List<ChatActivePrompt> prompts = const [],
  List<InboxCard> inbox = const [],
}) => ChatSyncSnapshot(
  conversations: conversations,
  conversationCursor: conversationCursor,
  inboxRevision: inboxRevision,
  resetConversations: resetConversations,
  continuation: continuation,
  deletedConversationIds: deletedConversationIds,
  closedPromptIds: closedPromptIds,
  prompts: prompts,
  inbox: inbox,
);

Future<T> _runInPlace<T>(ApolloDatabase db, DatabaseTask<T> task) => task(db);

final class _UnknownConnectivity implements ChatConnectivity {
  const new();

  @override
  Stream<ChatNetwork> get changes => const Stream.empty();

  @override
  Future<ChatNetwork> check() => Future.syncValue(ChatNetwork.unknown);
}

final class FakeBackgroundSending() implements BackgroundSending {
  bool isActive = false;

  @override
  Future<void> start() async => isActive = true;

  @override
  Future<void> stop() async => isActive = false;
}

final class TestChatStack._({
  required final ApolloDatabase db,
  required final DriftConversationRepository conversations,
  required final DriftMessageRepository messages,
  required final DriftOutboxRepository outbox,
  required final DriftChatLocalStore localStore,
  required final FakeChatGatewayClient gatewayClient,
  required final SequentialChatIdGenerator idGenerator,
  required final FixedChatClock clock,
  required final ManualChatDelayScheduler delayScheduler,
  required final ChatService service,
  required final ChatController controller,
}) {
  /// Opens a stack that disposes itself after the test.
  ///
  /// The [gateway] takes the place of the fake [gatewayClient]. The
  /// [prepareDatabase] callback runs before anything reads the database.
  static Future<TestChatStack> open({
    ChatGatewayClient? gateway,
    DateTime? initialTime,
    AttachmentStore? attachmentStore,
    ChatConnectivity connectivity = const _UnknownConnectivity(),
    BackgroundSending? backgroundSending,
    ChatException? sendError,
    ChatException? connectError,
    List<ChatActivePrompt>? syncedPrompts,
    List<InboxCard> syncedInbox = const [],
    ChatReconnectPolicy reconnectPolicy = const ChatReconnectPolicy(),
    int historyPageSize = defaultMessagePageSize,
    DatabaseTaskRunner runInBackground = _runInPlace,
    Future<void> Function(ApolloDatabase db)? prepareDatabase,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = ApolloDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await prepareDatabase?.call(db);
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
      now: clock.now,
      connectivity: connectivity,
      backgroundSending: backgroundSending,
      startTimer: delayScheduler.startTimer,
      reconnectPolicy: reconnectPolicy,
      historyPageSize: historyPageSize,
    );
    final stack = TestChatStack._(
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
      controller: ChatController(service: service),
    );
    addTearDown(stack.dispose);

    await db.customSelect('SELECT 1').get();
    return stack;
  }

  late final Future<void> _disposal = _dispose();

  Future<void> dispose() => _disposal;

  Future<void> _dispose() async {
    controller.dispose();
    await service.disconnect();
    await gatewayClient.dispose();
    await db.close();
  }
}
