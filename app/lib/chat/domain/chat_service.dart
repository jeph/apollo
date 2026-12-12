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
  final StreamController<Set<String>> _activeTurnsController =
      StreamController<Set<String>>.broadcast();
  StreamSubscription<ChatGatewayEvent>? _eventsSubscription;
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
    } on ChatException {
      return;
    }
  }

  Future<void> disconnect() async {
    await _eventsSubscription?.cancel();
    _eventsSubscription = null;
    final pending = _pendingEventQueue;
    if (pending != null) {
      await pending;
    }
    _clearActiveTurns();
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

  Future<void> clearAllLocalData() async {
    _clearActiveTurns();
    await _localStore.clearAll();
  }

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await disconnect();
    await _activeTurnsController.close();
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
    if (_eventsSubscription != null) {
      return;
    }
    _eventsSubscription = _gatewayClient.events.listen(_enqueueEvent);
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
        await _localStore.recordServerMessage(message);
      case ChatTurnEvent(:final conversationId, :final status):
        _updateTurnActivity(conversationId, status);
    }
  }

  void _updateTurnActivity(String conversationId, ChatTurnStatus status) {
    final changed = switch (status) {
      ChatTurnStatus.started => _activeTurnConversations.add(conversationId),
      ChatTurnStatus.finished ||
      ChatTurnStatus.stopped ||
      ChatTurnStatus.failed => _activeTurnConversations.remove(conversationId),
    };
    if (changed && !_activeTurnsController.isClosed) {
      _activeTurnsController.add(activeTurnConversations);
    }
  }

  void _clearActiveTurns() {
    if (_activeTurnConversations.isEmpty) {
      return;
    }
    _activeTurnConversations.clear();
    if (!_activeTurnsController.isClosed) {
      _activeTurnsController.add(const <String>{});
    }
  }
}
