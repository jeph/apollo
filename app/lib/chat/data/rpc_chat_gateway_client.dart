import 'dart:async';

import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class RpcChatGatewayClient implements ChatGatewayClient {
  new({
    required this._connectionService,
    this._protocolVersion = apolloProtocolVersion,
  });

  final GatewayConnectionService _connectionService;
  final int _protocolVersion;

  final StreamController<ChatGatewayEvent> _eventsController =
      StreamController<ChatGatewayEvent>.broadcast();
  final StreamController<ChatGatewayConnectionState> _connectionController =
      StreamController<ChatGatewayConnectionState>.broadcast();

  ChatGatewayConnectionState _connectionState =
      ChatGatewayConnectionState.disconnected;
  ChatGatewayTarget? _target;
  ConnectedGateway? _session;
  StreamSubscription<RpcServerEvent>? _sessionEventsSub;
  Future<void>? _pendingConnect;

  @override
  Stream<ChatGatewayEvent> get events => _eventsController.stream;

  @override
  Stream<ChatGatewayConnectionState> get connectionStates =>
      _connectionController.stream;

  @override
  ChatGatewayConnectionState get connectionState => _connectionState;

  @override
  Future<void> connect(ChatGatewayTarget target) async {
    _target = target;
    await _closeActiveSession();
    await _ensureConnected();
  }

  @override
  Future<ChatSendReceipt> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String text,
  }) {
    return _runSessionCall((session) async {
      final receipt = await session.client.send(
        conversationId: conversationId,
        clientMessageId: clientMessageId,
        text: text,
      );
      return ChatSendReceipt(
        conversationId: receipt.conversationId,
        clientMessageId: receipt.clientMessageId,
        deduplicated: receipt.deduplicated,
      );
    });
  }

  @override
  Future<ChatStopReceipt> stopTurn({required String conversationId}) {
    return _runSessionCall((session) async {
      final receipt = await session.client.stop(conversationId: conversationId);
      return ChatStopReceipt(
        conversationId: receipt.conversationId,
        stopped: receipt.stopped,
      );
    });
  }

  @override
  Future<List<ChatConversationSummary>> syncConversations() {
    return _runSessionCall((session) async {
      final snapshot = await session.client.sync();
      final summaries = <ChatConversationSummary>[];
      for (final item in snapshot.conversations) {
        if (!isValidConversationId(item.conversationId)) {
          continue;
        }
        summaries.add(
          ChatConversationSummary(
            conversationId: item.conversationId,
            title: item.title,
            titleSource: _mapTitleSource(item.titleSource),
            latestMessageId: item.latestMessageId,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              item.createdAtMs,
              isUtc: true,
            ),
            updatedAt: DateTime.fromMillisecondsSinceEpoch(
              item.updatedAtMs,
              isUtc: true,
            ),
          ),
        );
      }
      return List<ChatConversationSummary>.unmodifiable(summaries);
    });
  }

  @override
  Future<ChatRenameReceipt> renameConversation({
    required String conversationId,
    required String title,
  }) {
    return _runSessionCall((session) async {
      final receipt = await session.client.rename(
        conversationId: conversationId,
        title: title,
      );
      return ChatRenameReceipt(
        conversationId: receipt.conversationId,
        title: receipt.title,
        titleSource: _mapRequiredTitleSource(receipt.titleSource),
      );
    });
  }

  @override
  Future<ChatDeleteReceipt> deleteConversation({
    required String conversationId,
  }) {
    return _runSessionCall((session) async {
      final receipt = await session.client.delete(
        conversationId: conversationId,
      );
      return ChatDeleteReceipt(
        conversationId: receipt.conversationId,
        deleted: receipt.deleted,
      );
    });
  }

  Future<T> _runSessionCall<T>(
    Future<T> Function(ConnectedGateway session) action,
  ) async {
    await _ensureConnected();
    final session = _session;
    if (session == null) {
      throw const ChatGatewayUnavailableException('Not connected to Hermes');
    }

    try {
      return await action(session);
    } on InvalidRpcParamsException catch (error) {
      throw ChatSendRejectedException(error.message);
    } on NotFoundRpcException catch (error) {
      throw ChatConversationNotFoundException(error.message);
    } on ConflictRpcException catch (error) {
      throw ChatConversationConflictException(error.message);
    } on UnauthorizedRpcException catch (error) {
      throw ChatUnauthorizedException(error.message);
    } on GatewayUnavailableRpcException catch (error) {
      throw ChatGatewayUnavailableException(error.message);
    } on ApolloRpcException catch (error) {
      await _closeActiveSession();
      throw ChatGatewayUnavailableException(error.message);
    } on NoiseSessionException catch (error) {
      await _closeActiveSession();
      throw ChatGatewayUnavailableException(error.message);
    }
  }

  @override
  Future<void> disconnect() async {
    _target = null;
    await _closeActiveSession();
  }

  Future<void> _ensureConnected() async {
    if (_session != null &&
        _connectionState == ChatGatewayConnectionState.connected) {
      return;
    }
    final inFlight = _pendingConnect;
    if (inFlight != null) {
      await inFlight;
      return;
    }

    final target = _target;
    if (target == null) {
      throw const ChatGatewayUnavailableException('No paired gateway attached');
    }

    final connectFuture = _openSession(target);
    _pendingConnect = connectFuture;
    try {
      await connectFuture;
    } finally {
      if (identical(_pendingConnect, connectFuture)) {
        _pendingConnect = null;
      }
    }
  }

  Future<void> _openSession(ChatGatewayTarget target) async {
    _setConnectionState(ChatGatewayConnectionState.connecting);
    try {
      final session = await _connectionService.connectAndNegotiate(
        target: RelayConnectionTarget(
          relayUri: target.relayUri,
          mailboxId: target.mailboxId,
          deviceId: target.deviceId,
        ),
        psk: target.deviceSecret,
        remoteStaticPublicKey: target.pluginPublicKey,
        protocolVersion: _protocolVersion,
      );
      if (_target?.deviceId != target.deviceId) {
        await session.close();
        _setConnectionState(ChatGatewayConnectionState.disconnected);
        return;
      }

      _session = session;
      _sessionEventsSub = session.client.events.listen(
        _forwardServerEvent,
        onDone: () => unawaited(_handleSessionClosed(session)),
        onError: (_) => unawaited(_handleSessionClosed(session)),
      );
      _setConnectionState(ChatGatewayConnectionState.connected);
    } on UnauthorizedRpcException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatUnauthorizedException(error.message);
    } on NoiseSessionException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatGatewayUnavailableException(error.message);
    } on ApolloRpcException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatGatewayUnavailableException(error.message);
    }
  }

  void _forwardServerEvent(RpcServerEvent event) {
    if (_eventsController.isClosed) {
      return;
    }
    final domainEvent = _mapServerEvent(event);
    if (domainEvent != null) {
      _eventsController.add(domainEvent);
    }
  }

  ChatGatewayEvent? _mapServerEvent(RpcServerEvent event) {
    return switch (event) {
      TurnServerEvent() => _mapTurnEvent(event),
      MessageServerEvent() => _mapMessageEvent(event),
      DeltaServerEvent() => _mapDeltaEvent(event),
      ConversationServerEvent() => _mapConversationEvent(event),
      UnknownServerEvent() => null,
    };
  }

  ChatConversationEvent? _mapConversationEvent(ConversationServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    return ChatConversationEvent(
      conversationId: event.conversationId,
      action: switch (event.action) {
        RpcConversationAction.created => ChatConversationAction.created,
        RpcConversationAction.updated => ChatConversationAction.updated,
        RpcConversationAction.deleted => ChatConversationAction.deleted,
      },
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        event.timestampMs,
        isUtc: true,
      ),
      title: event.title,
      titleSource: _mapTitleSource(event.titleSource),
      latestMessageId: event.latestMessageId,
      createdAt: event.createdAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              event.createdAtMs!,
              isUtc: true,
            ),
      updatedAt: event.updatedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              event.updatedAtMs!,
              isUtc: true,
            ),
    );
  }

  ChatConversationTitleSource? _mapTitleSource(
    RpcConversationTitleSource? source,
  ) {
    return source == null ? null : _mapRequiredTitleSource(source);
  }

  ChatConversationTitleSource _mapRequiredTitleSource(
    RpcConversationTitleSource source,
  ) {
    return switch (source) {
      RpcConversationTitleSource.derived => ChatConversationTitleSource.derived,
      RpcConversationTitleSource.llm => ChatConversationTitleSource.llm,
      RpcConversationTitleSource.user => ChatConversationTitleSource.user,
    };
  }

  ChatDeltaEvent? _mapDeltaEvent(DeltaServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    return ChatDeltaEvent(
      conversationId: event.conversationId,
      delta: event.delta,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        event.timestampMs,
        isUtc: true,
      ),
      reset: event.reset,
    );
  }

  ChatTurnEvent? _mapTurnEvent(TurnServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    final clientMessageId = event.clientMessageId;
    if (clientMessageId != null && !isValidClientMessageId(clientMessageId)) {
      return null;
    }
    return ChatTurnEvent(
      conversationId: event.conversationId,
      status: switch (event.status) {
        RpcTurnStatus.started => ChatTurnStatus.started,
        RpcTurnStatus.finished => ChatTurnStatus.finished,
        RpcTurnStatus.stopped => ChatTurnStatus.stopped,
        RpcTurnStatus.failed => ChatTurnStatus.failed,
      },
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        event.timestampMs,
        isUtc: true,
      ),
      clientMessageId: clientMessageId,
      error: event.error,
    );
  }

  ChatIncomingMessageEvent? _mapMessageEvent(MessageServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    final clientMessageId = event.clientMessageId;
    if (clientMessageId != null && !isValidClientMessageId(clientMessageId)) {
      return null;
    }
    return ChatIncomingMessageEvent(
      IncomingChatMessage(
        conversationId: event.conversationId,
        serverMessageId: event.messageId,
        clientMessageId: clientMessageId,
        role: switch (event.role) {
          RpcMessageRole.user => ChatMessageRole.user,
          RpcMessageRole.assistant => ChatMessageRole.assistant,
        },
        content: event.content,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          event.timestampMs,
          isUtc: true,
        ),
      ),
    );
  }

  Future<void> _handleSessionClosed(ConnectedGateway closed) async {
    if (!identical(_session, closed)) {
      return;
    }
    await _closeActiveSession();
  }

  Future<void> _closeActiveSession() async {
    await _sessionEventsSub?.cancel();
    _sessionEventsSub = null;

    final session = _session;
    _session = null;
    if (session != null) {
      await _ignoreCloseErrors(session.close());
    }
    _setConnectionState(ChatGatewayConnectionState.disconnected);
  }

  void _setConnectionState(ChatGatewayConnectionState next) {
    if (_connectionState == next) {
      return;
    }
    _connectionState = next;
    if (!_connectionController.isClosed) {
      _connectionController.add(next);
    }
  }
}

Future<void> _ignoreCloseErrors(Future<void> future) async {
  try {
    await future;
  } on Object {
    return;
  }
}
