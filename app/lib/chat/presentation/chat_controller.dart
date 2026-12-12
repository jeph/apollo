import 'dart:async';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:flutter/foundation.dart';

final class ChatController extends ChangeNotifier {
  new({required this._service})
    : _connectionState = _service.connectionState,
      _activeTurnConversations = _service.activeTurnConversations {
    _conversationsSub = _service.watchConversations().listen((items) {
      _conversations = items;
      notifyListeners();
    });
    _activeTurnsSub = _service.watchActiveTurnConversations().listen((active) {
      _activeTurnConversations = active;
      notifyListeners();
    });
    _connectionStateSub = _service.connectionStates.listen((state) {
      _connectionState = state;
      notifyListeners();
    });
  }

  final ChatService _service;

  late final StreamSubscription<List<Conversation>> _conversationsSub;
  late final StreamSubscription<Set<String>> _activeTurnsSub;
  late final StreamSubscription<ChatGatewayConnectionState> _connectionStateSub;

  StreamSubscription<Conversation?>? _activeConversationSub;
  StreamSubscription<List<ChatMessage>>? _activeMessagesSub;
  StreamSubscription<List<OutboxMessage>>? _activeOutboxSub;

  List<Conversation> _conversations = const [];
  String? _activeConversationId;
  Conversation? _activeConversation;
  List<ChatMessage> _activeMessages = const [];
  List<OutboxMessage> _activeOutbox = const [];
  List<ChatTimelineEntry> _activeTimeline = const [];
  Set<String> _activeTurnConversations;
  ChatGatewayConnectionState _connectionState;
  String? _composerError;
  bool _isDisposed = false;

  List<Conversation> get conversations => _conversations;

  String? get activeConversationId => _activeConversationId;

  Conversation? get activeConversation => _activeConversation;

  List<ChatTimelineEntry> get activeTimeline => _activeTimeline;

  ChatGatewayConnectionState get connectionState => _connectionState;

  String? get composerError => _composerError;

  bool get isActiveConversationWorking =>
      _activeConversationId != null &&
      _activeTurnConversations.contains(_activeConversationId);

  DateTime now() => _service.now();

  Future<void> attachGateway(ChatGatewayTarget target) {
    return _service.connect(target);
  }

  Future<void> detachGateway() {
    return _service.disconnect();
  }

  void startNewConversation() {
    if (_activeConversationId == null && _composerError == null) {
      return;
    }
    _clearActiveConversationState();
    _composerError = null;
    notifyListeners();
  }

  void openConversation(String conversationId) {
    final validatedId = validateConversationId(conversationId);
    if (_activeConversationId == validatedId) {
      return;
    }
    _clearActiveConversationState();
    _activeConversationId = validatedId;
    _composerError = null;

    _activeConversationSub = _service.watchConversation(validatedId).listen((
      conversation,
    ) {
      _activeConversation = conversation;
      notifyListeners();
    });
    _activeMessagesSub = _service.watchMessages(validatedId).listen((messages) {
      _activeMessages = messages;
      _rebuildTimeline();
      notifyListeners();
    });
    _activeOutboxSub = _service.watchOutbox(validatedId).listen((outbox) {
      _activeOutbox = outbox;
      _rebuildTimeline();
      notifyListeners();
    });

    notifyListeners();
  }

  Future<bool> submitMessage(String rawText) async {
    final validationError = outgoingMessageValidationError(rawText);
    if (validationError != null) {
      _composerError = validationError;
      notifyListeners();
      return false;
    }

    _composerError = null;
    final currentId = _activeConversationId;
    final OutboxMessage enqueued;
    if (currentId == null) {
      enqueued = await _service.enqueueNewConversation(rawText);
      if (_isDisposed) {
        return true;
      }
      openConversation(enqueued.conversationId);
    } else {
      enqueued = await _service.enqueueMessage(
        conversationId: currentId,
        rawText: rawText,
      );
    }

    unawaited(_service.dispatchOutboxMessage(enqueued));
    return true;
  }

  Future<void> clearLocalData() async {
    _clearActiveConversationState();
    _composerError = null;
    await _service.clearAllLocalData();
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _rebuildTimeline() {
    _activeTimeline = mergeConversationTimeline(
      messages: _activeMessages,
      outbox: _activeOutbox,
    );
  }

  void _clearActiveConversationState() {
    unawaited(_activeConversationSub?.cancel());
    unawaited(_activeMessagesSub?.cancel());
    unawaited(_activeOutboxSub?.cancel());
    _activeConversationSub = null;
    _activeMessagesSub = null;
    _activeOutboxSub = null;
    _activeConversationId = null;
    _activeConversation = null;
    _activeMessages = const [];
    _activeOutbox = const [];
    _activeTimeline = const [];
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_conversationsSub.cancel());
    unawaited(_activeTurnsSub.cancel());
    unawaited(_connectionStateSub.cancel());
    _clearActiveConversationState();
    super.dispose();
  }
}
