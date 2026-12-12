import 'dart:async';

import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_repositories.dart';
import 'package:apollo/chat/domain/chat_validation.dart';

final class ChatService {
  new({
    required this._conversations,
    required this._messages,
    required this._outbox,
    required this._localStore,
    required this._gatewayClient,
    required this._idGenerator,
    required this._clock,
  });

  final ConversationRepository _conversations;
  final MessageRepository _messages;
  final OutboxRepository _outbox;
  final ChatLocalStore _localStore;
  final ChatGatewayClient _gatewayClient;
  final ChatIdGenerator _idGenerator;
  final ChatClock _clock;

  final Set<String> _activeTurnConversations = <String>{};
  final Set<String> _stoppingConversations = <String>{};
  final Map<String, StreamingDraft> _streamingDrafts =
      <String, StreamingDraft>{};
  final StreamController<Set<String>> _activeTurnsController =
      StreamController<Set<String>>.broadcast();
  final StreamController<Set<String>> _stoppingTurnsController =
      StreamController<Set<String>>.broadcast();
  final StreamController<Map<String, StreamingDraft>>
  _streamingDraftsController =
      StreamController<Map<String, StreamingDraft>>.broadcast();
  final StreamController<ChatMessage> _recordedMessagesController =
      StreamController<ChatMessage>.broadcast();
  final StreamController<String> _deletedConversationsController =
      StreamController<String>.broadcast();
  StreamSubscription<ChatGatewayEvent>? _eventsSubscription;
  StreamSubscription<ChatGatewayConnectionState>? _connectionSubscription;
  Future<void>? _pendingEventQueue;
  bool _disposed = false;

  Stream<List<Conversation>> watchConversations() => _conversations.watchAll();

  Stream<Conversation?> watchConversation(String conversationId) =>
      _conversations.watchById(conversationId);

  Stream<List<ChatMessage>> watchMessages(String conversationId) =>
      _messages.watchByConversation(conversationId);

  Stream<List<OutboxMessage>> watchOutbox(String conversationId) =>
      _outbox.watchByConversation(conversationId);

  Stream<Set<String>> watchActiveTurnConversations() =>
      _activeTurnsController.stream;

  Set<String> get activeTurnConversations =>
      Set<String>.unmodifiable(_activeTurnConversations);

  Stream<Set<String>> watchStoppingConversations() =>
      _stoppingTurnsController.stream;

  Set<String> get stoppingConversations =>
      Set<String>.unmodifiable(_stoppingConversations);

  Stream<Map<String, StreamingDraft>> watchStreamingDrafts() =>
      _streamingDraftsController.stream;

  Map<String, StreamingDraft> get streamingDrafts =>
      Map<String, StreamingDraft>.unmodifiable(_streamingDrafts);

  Stream<ChatMessage> watchRecordedMessages() =>
      _recordedMessagesController.stream;

  Stream<String> watchDeletedConversations() =>
      _deletedConversationsController.stream;

  Stream<ChatGatewayConnectionState> get connectionStates =>
      _gatewayClient.connectionStates;

  ChatGatewayConnectionState get connectionState =>
      _gatewayClient.connectionState;

  DateTime now() => _clock.now();

  Future<void> connect(ChatGatewayTarget target) async {
    await _outbox.resetInFlightToPending(updatedAt: _clock.now());
    _ensureEventsSubscribed();
    try {
      await _gatewayClient.connect(target);
      await syncConversations();
    } on ChatException {
      return;
    }
  }

  Future<void> syncConversations() async {
    final summaries = await _gatewayClient.syncConversations();
    final deletedIds = await _localStore.reconcileSyncedConversations(
      summaries,
    );
    for (final conversationId in deletedIds) {
      _clearConversationLiveState(conversationId);
      _emitDeletedConversation(conversationId);
    }
  }

  Future<ChatRenameReceipt> renameConversation({
    required String conversationId,
    required String rawTitle,
  }) async {
    final validatedId = validateConversationId(conversationId);
    final normalizedTitle = validateConversationTitle(rawTitle);
    final receipt = await _gatewayClient.renameConversation(
      conversationId: validatedId,
      title: normalizedTitle,
    );
    await _conversations.updateTitle(validatedId, title: receipt.title);
    return receipt;
  }

  Future<bool> deleteConversation(String conversationId) async {
    final validatedId = validateConversationId(conversationId);
    final receipt = await _gatewayClient.deleteConversation(
      conversationId: validatedId,
    );
    await _localStore.deleteConversation(validatedId);
    _clearConversationLiveState(validatedId);
    _emitDeletedConversation(validatedId);
    return receipt.deleted;
  }

  Future<void> disconnect() async {
    await _eventsSubscription?.cancel();
    _eventsSubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    final pending = _pendingEventQueue;
    if (pending != null) {
      await pending;
    }
    _clearAllLiveState();
    await _gatewayClient.disconnect();
  }

  Future<OutboxMessage> enqueueNewConversation(String rawText) {
    final text = validateOutgoingMessageText(rawText);
    final conversationId = validateConversationId(
      _idGenerator.nextConversationId(),
    );
    return _enqueueValidatedMessage(conversationId: conversationId, text: text);
  }

  Future<OutboxMessage> enqueueMessage({
    required String conversationId,
    required String rawText,
  }) {
    final validatedConversationId = validateConversationId(conversationId);
    final text = validateOutgoingMessageText(rawText);
    return _enqueueValidatedMessage(
      conversationId: validatedConversationId,
      text: text,
    );
  }

  Future<void> dispatchOutboxMessage(OutboxMessage message) async {
    await _outbox.markSending(message.clientMessageId, updatedAt: _clock.now());
    try {
      await _gatewayClient.sendMessage(
        conversationId: message.conversationId,
        clientMessageId: message.clientMessageId,
        text: message.text,
      );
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
    } on ChatGatewayUnavailableException {
      await _outbox.markPending(
        message.clientMessageId,
        updatedAt: _clock.now(),
      );
    }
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
      if (_stoppingConversations.remove(validatedId)) {
        _emitStoppingConversations();
      }
    }
  }

  Future<void> clearAllLocalData() async {
    _clearAllLiveState();
    await _localStore.clearAll();
  }

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await disconnect();
    await _activeTurnsController.close();
    await _stoppingTurnsController.close();
    await _streamingDraftsController.close();
    await _recordedMessagesController.close();
    await _deletedConversationsController.close();
  }

  Future<OutboxMessage> _enqueueValidatedMessage({
    required String conversationId,
    required String text,
  }) async {
    final clientMessageId = validateClientMessageId(
      _idGenerator.nextClientMessageId(),
    );
    final timestamp = _clock.now().toUtc();
    final outboxMessage = OutboxMessage(
      clientMessageId: clientMessageId,
      conversationId: conversationId,
      text: text,
      createdAt: timestamp,
      updatedAt: timestamp,
    );
    await _localStore.enqueueLocalMessage(
      outboxMessage: outboxMessage,
      conversationCreatedAt: timestamp,
    );
    return outboxMessage;
  }

  void _ensureEventsSubscribed() {
    _eventsSubscription ??= _gatewayClient.events.listen(_enqueueEvent);
    _connectionSubscription ??= _gatewayClient.connectionStates.listen(
      _handleConnectionStateChanged,
    );
  }

  void _handleConnectionStateChanged(ChatGatewayConnectionState state) {
    if (state == ChatGatewayConnectionState.disconnected) {
      _clearAllLiveState();
    }
  }

  void _enqueueEvent(ChatGatewayEvent event) {
    final previous = _pendingEventQueue ?? Future<void>.value();
    late final Future<void> current;
    current = previous.then((_) => _handleGatewayEvent(event)).whenComplete(() {
      if (identical(_pendingEventQueue, current)) {
        _pendingEventQueue = null;
      }
    });
    _pendingEventQueue = current;
  }

  Future<void> _handleGatewayEvent(ChatGatewayEvent event) async {
    switch (event) {
      case ChatIncomingMessageEvent(:final message):
        final stored = await _localStore.recordServerMessage(message);
        if (!_recordedMessagesController.isClosed) {
          _recordedMessagesController.add(stored);
        }
        if (message.role == ChatMessageRole.assistant) {
          _clearStreamingDraft(message.conversationId);
        }
      case ChatTurnEvent(:final conversationId, :final status):
        _updateTurnActivity(conversationId, status);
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
      case ChatConversationEvent():
        await _localStore.applyConversationEvent(event);
        if (event.action == ChatConversationAction.deleted) {
          _clearConversationLiveState(event.conversationId);
          _emitDeletedConversation(event.conversationId);
        }
    }
  }

  void _updateTurnActivity(String conversationId, ChatTurnStatus status) {
    if (status == ChatTurnStatus.started) {
      final added = _activeTurnConversations.add(conversationId);
      _clearStreamingDraft(conversationId);
      if (added) {
        _emitActiveTurns();
      }
      return;
    }
    _clearConversationLiveState(conversationId);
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
    final text = reset
        ? delta
        : '${_streamingDrafts[conversationId]?.text ?? ''}$delta';
    _streamingDrafts[conversationId] = StreamingDraft(
      conversationId: conversationId,
      text: text,
      updatedAt: timestamp,
    );
    _emitStreamingDrafts();
  }

  void _clearConversationLiveState(String conversationId) {
    if (_activeTurnConversations.remove(conversationId)) {
      _emitActiveTurns();
    }
    _clearStreamingDraft(conversationId);
  }

  void _clearStreamingDraft(String conversationId) {
    if (_streamingDrafts.remove(conversationId) != null) {
      _emitStreamingDrafts();
    }
  }

  void _clearAllLiveState() {
    if (_activeTurnConversations.isNotEmpty) {
      _activeTurnConversations.clear();
      _emitActiveTurns();
    }
    if (_streamingDrafts.isNotEmpty) {
      _streamingDrafts.clear();
      _emitStreamingDrafts();
    }
  }

  void _emitActiveTurns() {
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

  void _emitDeletedConversation(String conversationId) {
    if (!_deletedConversationsController.isClosed) {
      _deletedConversationsController.add(conversationId);
    }
  }
}
