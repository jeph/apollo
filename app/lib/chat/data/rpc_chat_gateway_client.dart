import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/shared/utc_epoch.dart';

final class RpcChatGatewayClient({
  required final GatewayConnectionService _connectionService,
}) implements ChatGatewayClient {
  final StreamController<ChatGatewayEvent> _eventsController =
      StreamController<ChatGatewayEvent>.broadcast();
  final StreamController<ChatGatewayConnectionState> _connectionController =
      StreamController<ChatGatewayConnectionState>.broadcast();

  ChatGatewayConnectionState _connectionState =
      ChatGatewayConnectionState.disconnected;
  ChatGatewayTarget? _target;
  ApolloRpcClient? _session;
  PushChannel? _pushChannel;
  StreamSubscription<RpcServerEvent>? _sessionEventsSub;
  Future<void>? _pendingConnect;
  VisibleChats _visible = const VisibleChats(conversationIds: {}, previews: {});
  bool _awaitingReply = false;

  /// Null while the device isn't connected to Hermes.
  ApolloRpcClient? get rpcClient => _session;

  @override
  void setAwaitingReply({required bool awaiting}) {
    _awaitingReply = awaiting;
    _session?.setAwaitingReply(awaiting: awaiting);
  }

  @override
  void checkConnection() => _session?.checkConnection();

  @override
  void setVisibility(VisibleChats visible) {
    _visible = visible;
    _session?.setVisibility(visible);
  }

  @override
  Future<void> shareScreen(String requestId, SharedScreen screen) =>
      _answerRequest((client) => client.shareScreen(requestId, screen));

  @override
  Future<void> refuseScreen(String requestId, ScreenCaptureFailure reason) =>
      _answerRequest((client) => client.refuseScreen(requestId, reason));

  @override
  Future<void> reportAndroidAction(
    String requestId,
    AndroidActionResult result,
  ) =>
      _answerRequest((client) => client.reportAndroidAction(requestId, result));

  @override
  Future<void> reportAndroidFailure(
    String requestId,
    AndroidControlFailure failure,
  ) => _answerRequest(
    (client) => client.reportAndroidFailure(requestId, failure),
  );

  Future<void> _answerRequest(
    Future<void> Function(ApolloRpcClient client) answer,
  ) async {
    if (_session == null) {
      throw const ChatGatewayUnavailableException('Not connected to Hermes');
    }
    await _runSessionCall((session) async {
      try {
        await answer(session);
      } on RpcTransportException catch (error) {
        if (error.errorCode == null) rethrow;
        throw ChatGatewayUnavailableException(error.message);
      }
    });
  }

  @override
  Stream<ChatGatewayEvent> get events => _eventsController.stream;

  @override
  Stream<ChatGatewayConnectionState> get connectionStates =>
      _connectionController.stream;

  @override
  ChatGatewayConnectionState get connectionState => _connectionState;

  @override
  Future<void> connect(
    ChatGatewayTarget target, {
    SyncPosition? syncFrom,
  }) async {
    _target = target;
    await _closeActiveSession();
    await _ensureConnected(syncFrom: syncFrom);
  }

  @override
  PushChannel? pushChannel({
    required String mailboxId,
    required String deviceId,
  }) {
    final target = _target;
    if (target == null ||
        target.mailboxId != mailboxId ||
        target.deviceId != deviceId) {
      return null;
    }
    return _pushChannel;
  }

  @override
  Future<ChatSendReceipt> sendMessage(OutboxMessage message) {
    return _runSessionCall((session) async {
      final SendReceipt receipt;
      try {
        receipt = await session.send(message);
      } on NotFoundRpcException catch (error) {
        if (message.inboxCardId == null) rethrow;
        throw ChatSendRejectedException(error.message);
      } on ConflictRpcException catch (error) {
        throw ChatSendRejectedException(error.message);
      }
      return ChatSendReceipt(
        deduplicated: receipt.deduplicated,
        pending: receipt.pending,
        attachments: receipt.attachments,
      );
    });
  }

  @override
  Future<int?> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
    String? clientMessageId,
  }) => _runSessionCall(
    (session) => session.addSpokenLines(
      conversationId: conversationId,
      lines: lines,
      clientMessageId: clientMessageId,
    ),
  );

  @override
  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  }) => _runSessionCall(
    (session) => session.cancelQueued(
      conversationId: conversationId,
      clientMessageId: clientMessageId,
    ),
  );

  Future<String> downloadAttachment(
    ChatAttachment attachment, {
    required int offset,
    required Future<void> Function(Uint8List) write,
  }) async {
    var received = offset;
    var stalledAttempts = 0;
    while (true) {
      final resumedAt = received;
      ApolloRpcClient? attempted;
      try {
        return await _downloadOverSession(
          attachment,
          offset: received,
          onSession: (session) => attempted = session,
          write: (bytes) async {
            await write(bytes);
            received += bytes.length;
          },
        );
      } on ChatGatewayUnavailableException {
        if (attempted != null) {
          stalledAttempts = received > resumedAt ? 0 : stalledAttempts + 1;
          final hermesRefused = identical(attempted, _session);
          if (hermesRefused || stalledAttempts == maxStalledDownloadAttempts) {
            rethrow;
          }
        }
        await _untilConnected();
      }
    }
  }

  Future<void> _untilConnected() async {
    if (_connectionState == ChatGatewayConnectionState.connected) return;
    await connectionStates.firstWhere(
      (state) => state == ChatGatewayConnectionState.connected,
    );
  }

  Future<String> _downloadOverSession(
    ChatAttachment attachment, {
    required int offset,
    required void Function(ApolloRpcClient) onSession,
    required Future<void> Function(Uint8List) write,
  }) {
    return _runSessionCall((session) async {
      onSession(session);
      try {
        return await session.downloadAttachment(
          attachment,
          offset: offset,
          write: write,
        );
      } on NotFoundRpcException {
        throw const ChatAttachmentUnavailableException('Attachment not found.');
      } on RpcTransportException catch (error) {
        if (error.errorCode == null) rethrow;
        throw GatewayUnavailableRpcException(error.message);
      } on InvalidRpcParamsException {
        throw const ChatAttachmentUnavailableException('Invalid attachment.');
      }
    });
  }

  @override
  Future<void> readConversation({
    required String conversationId,
    required int throughId,
  }) => _runSessionCall(
    (session) => session.readConversation(
      conversationId: conversationId,
      throughId: throughId,
    ),
  );

  @override
  Future<void> readInbox({required int throughId}) =>
      _runSessionCall((session) => session.readInbox(throughId: throughId));

  @override
  Future<void> acknowledge({required String eventId, bool isSeen = true}) =>
      _runSessionCall(
        (session) => session.ack(eventId: eventId, isSeen: isSeen),
      );

  @override
  Future<bool> stopTurn({required String conversationId}) => _runSessionCall(
    (session) => session.stop(conversationId: conversationId),
  );

  @override
  Future<void> respondToPrompt({
    required String promptId,
    required String conversationId,
    required ChatPromptResponse response,
  }) => _runSessionCall(
    (session) => session.respond(
      promptId: promptId,
      conversationId: conversationId,
      response: response,
    ),
  );

  @override
  Future<ChatSyncSnapshot> sync({
    int inboxRevision = 0,
    String? conversationCursor,
    List<String> knownPromptIds = const [],
    int? continuation,
  }) {
    return _runSessionCall((session) async {
      final snapshot = await session.sync(
        inboxRevision: inboxRevision,
        conversationCursor: conversationCursor,
        knownPromptIds: knownPromptIds,
        continuation: continuation,
      );
      return ChatSyncSnapshot(
        conversationCursor: snapshot.conversationCursor,
        inboxRevision: snapshot.inboxRevision,
        resetConversations: snapshot.resetConversations,
        continuation: snapshot.continuation,
        deletedConversationIds: snapshot.deletedConversationIds,
        closedPromptIds: snapshot.closedPromptIds,
        conversations: [
          for (final item in snapshot.conversations)
            if (isValidConversationId(item.conversationId))
              Conversation(
                id: item.conversationId,
                title: item.title,
                emoji: item.emoji,
                latestMessageId: item.latestMessageId,
                latestMessagePreview: item.latestMessagePreview,
                lastReadMessageId: item.lastReadMessageId,
                updatedAt: fromUtcEpochMs(item.updatedAtMs),
              ),
        ],
        prompts: [
          for (final prompt in snapshot.prompts) ?_mapActivePrompt(prompt),
        ],
        inbox: snapshot.inbox,
      );
    });
  }

  @override
  Future<List<SlashCommand>> fetchCommands() {
    return _runSessionCall((session) async {
      final commands = await session.commands();
      return commands
          .map(
            (command) => SlashCommand(
              name: command.name,
              description: command.description,
              aliases: command.aliases,
              argsHint: command.argsHint,
              subcommands: command.subcommands,
            ),
          )
          .toList(growable: false);
    });
  }

  @override
  Future<String> renameConversation({
    required String conversationId,
    required String title,
  }) => _runSessionCall(
    (session) => session.rename(conversationId: conversationId, title: title),
  );

  @override
  Future<void> deleteConversation({required String conversationId}) =>
      _runSessionCall(
        (session) => session.delete(conversationId: conversationId),
      );

  @override
  Future<ChatHistoryPage> fetchHistory({
    required String conversationId,
    required int limit,
    int? afterId,
    int? beforeId,
    String? fingerprint,
  }) {
    return _runSessionCall((session) async {
      final page = await session.history(
        conversationId: conversationId,
        afterId: afterId,
        beforeId: beforeId,
        limit: limit,
        fingerprint: fingerprint,
      );
      return ChatHistoryPage(
        messages: [
          for (final item in page.messages) ?_mapMessage(conversationId, item),
        ],
        hasMore: page.hasMore,
        unchanged: page.unchanged,
      );
    });
  }

  @override
  Future<MessageMatchPage> searchMessages(String query, {int? beforeId}) =>
      _runSessionCall((session) => session.search(query, beforeId: beforeId));

  Future<T> _runSessionCall<T>(
    Future<T> Function(ApolloRpcClient session) action,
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
      await _closeSession(session);
      throw _unavailable(error);
    }
  }

  @override
  Future<void> disconnect() async {
    _target = null;
    await _closeActiveSession();
  }

  Future<void> _ensureConnected({SyncPosition? syncFrom}) async {
    if (_session != null &&
        _connectionState == ChatGatewayConnectionState.connected) {
      return;
    }
    if (_pendingConnect case final inFlight?) return await inFlight;
    final target = _target;
    if (target == null) {
      throw const ChatGatewayUnavailableException('No paired gateway attached');
    }
    final connecting = _pendingConnect = _openSession(target, syncFrom);
    try {
      await connecting;
    } finally {
      _pendingConnect = null;
    }
  }

  Future<void> _openSession(
    ChatGatewayTarget target,
    SyncPosition? syncFrom,
  ) async {
    _setConnectionState(ChatGatewayConnectionState.connecting);
    try {
      final session = await _connectionService.connectAndNegotiate(
        target: RelayConnectionTarget.device(
          relayUri: target.relayUri,
          mailboxId: target.mailboxId,
          psk: target.deviceSecret,
          pluginPublicKey: target.pluginPublicKey,
          deviceId: target.deviceId,
          relayPassword: target.relayPassword,
        ),
        syncFrom: syncFrom,
      );
      if (_target != target) {
        await session.close();
        _setConnectionState(ChatGatewayConnectionState.disconnected);
        return;
      }

      _session = session;
      _pushChannel = _RpcPushChannel(session);
      _sessionEventsSub = session.events.listen(
        _forwardServerEvent,
        onDone: () => unawaited(_closeSession(session)),
        onError: (_) => unawaited(_closeSession(session)),
      );
      session
        ..setAwaitingReply(awaiting: _awaitingReply)
        // Also when nothing is visible, because Hermes may still go by what the
        // connection before this one said.
        ..setVisibility(_visible);
      _setConnectionState(ChatGatewayConnectionState.connected);
    } on ApolloRpcException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw switch (error) {
        UnauthorizedRpcException() => ChatUnauthorizedException(error.message),
        UnsupportedProtocolVersionException(:final protocolVersion) =>
          ChatVersionMismatchException(
            error.message,
            mismatch: ProtocolMismatch(pluginProtocolVersion: protocolVersion),
          ),
        _ => _unavailable(error),
      };
    }
  }

  void _forwardServerEvent(RpcServerEvent event) {
    final domainEvent = _mapServerEvent(event);
    if (domainEvent != null) {
      _eventsController.add(domainEvent);
    }
  }

  ChatGatewayEvent? _mapServerEvent(RpcServerEvent event) {
    return switch (event) {
      InboxServerEvent() => ChatInboxEvent(
        card: event.card,
        eventId: event.eventId,
      ),
      NoticeSeenServerEvent(:final seenId) => ChatNoticeSeenEvent(seenId),
      TurnServerEvent() => _mapTurnEvent(event),
      MessageServerEvent() => _mapMessageEvent(event),
      PendingMessageServerEvent() =>
        isValidConversationId(event.conversationId) &&
                isValidClientMessageId(event.clientMessageId)
            ? ChatPendingMessageEvent(
                PendingChatMessage(
                  conversationId: event.conversationId,
                  clientMessageId: event.clientMessageId,
                  text: event.text,
                  isQueued: event.isQueued,
                  attachments: event.attachments,
                ),
                removed: event.removed,
              )
            : null,
      SpokenLinesServerEvent() =>
        isValidConversationId(event.conversationId)
            ? ChatSpokenLinesEvent(
                conversationId: event.conversationId,
                messageId: event.messageId,
                lines: event.lines,
              )
            : null,
      DeltaServerEvent() => _mapDeltaEvent(event),
      StepServerEvent() => _mapStepEvent(event),
      StepDeltaServerEvent() =>
        isValidConversationId(event.conversationId) &&
                event.stepId.trim().isNotEmpty
            ? ChatStepDeltaEvent(
                conversationId: event.conversationId,
                stepId: event.stepId,
                delta: event.delta,
              )
            : null,
      ConversationServerEvent() => _mapConversationEvent(event),
      ConversationReadServerEvent() =>
        isValidConversationId(event.conversationId) && event.throughId > 0
            ? ChatConversationReadEvent(
                conversationId: event.conversationId,
                throughId: event.throughId,
              )
            : null,
      PromptServerEvent() => _mapPromptEvent(event),
      PromptClosedServerEvent(:final promptId) =>
        isValidPromptId(promptId) ? ChatPromptClosedEvent(promptId) : null,
      ScreenRequestServerEvent() =>
        isValidConversationId(event.conversationId)
            ? ChatScreenRequestEvent(
                requestId: event.requestId,
                conversationId: event.conversationId,
                picture: event.picture,
              )
            : null,
      AndroidActionServerEvent() =>
        isValidConversationId(event.conversationId)
            ? ChatAndroidActionEvent(
                requestId: event.requestId,
                conversationId: event.conversationId,
                action: event.action,
              )
            : null,
    };
  }

  ChatPromptEvent? _mapPromptEvent(PromptServerEvent event) {
    final mapped = _mapActivePrompt(event.prompt);
    return mapped == null
        ? null
        : ChatPromptEvent(mapped, eventId: event.eventId);
  }

  ChatActivePrompt? _mapActivePrompt(RpcActivePrompt prompt) {
    if (!isValidConversationId(prompt.conversationId) ||
        !isValidPromptId(prompt.promptId)) {
      return null;
    }
    final content = switch (prompt.kind) {
      RpcPromptKind.question => switch (prompt.question) {
        final question? => _mapQuestionPrompt(question),
        null => null,
      },
      RpcPromptKind.approval => switch (prompt.approval) {
        final approval? => _mapApprovalPrompt(approval),
        null => null,
      },
      RpcPromptKind.modelPicker => switch (prompt.modelPicker) {
        final picker? => _mapModelPickerPrompt(picker),
        null => null,
      },
      RpcPromptKind.choicePicker => switch (prompt.choicePicker) {
        final picker? => _mapChoicePickerPrompt(picker),
        null => null,
      },
      RpcPromptKind.slashConfirm => switch (prompt.slashConfirm) {
        final confirm? => _mapSlashConfirmPrompt(confirm),
        null => null,
      },
    };
    if (content == null) return null;
    return ChatActivePrompt(
      promptId: prompt.promptId,
      conversationId: prompt.conversationId,
      timestamp: fromUtcEpochMs(prompt.timestampMs),
      content: content,
    );
  }

  ChatQuestionPrompt _mapQuestionPrompt(RpcQuestionPrompt question) {
    return ChatQuestionPrompt(
      question: question.question,
      choices: question.choices
          .map(
            (choice) => ChatPromptChoice(
              label: choice.label,
              recommended: choice.recommended,
            ),
          )
          .toList(growable: false),
      multiSelect: question.multiSelect,
    );
  }

  ChatApprovalPrompt _mapApprovalPrompt(RpcApprovalPrompt approval) {
    return ChatApprovalPrompt(
      command: approval.command,
      reason: approval.reason,
      actions: approval.actions.map(_mapPromptAction).toList(growable: false),
      timeoutSeconds: approval.timeoutSeconds,
    );
  }

  ChatModelPickerPrompt _mapModelPickerPrompt(RpcModelPickerPrompt picker) {
    return ChatModelPickerPrompt(
      currentModel: _nonBlank(picker.currentModel),
      currentProviderName: _nonBlank(picker.currentProviderName),
      providers: picker.providers
          .map(
            (provider) => ChatModelPickerProvider(
              slug: provider.slug,
              name: provider.name,
              isCurrent: provider.isCurrent,
              totalModels: provider.totalModels,
              planLine: _nonBlank(provider.planLine),
              models: provider.models
                  .map(
                    (model) => ChatModelPickerModel(
                      modelId: model.modelId,
                      isCurrent: model.isCurrent,
                      usageBadge: _nonBlank(model.usageBadge),
                    ),
                  )
                  .toList(growable: false),
            ),
          )
          .toList(growable: false),
    );
  }

  ChatChoicePickerPrompt _mapChoicePickerPrompt(RpcChoicePickerPrompt picker) {
    return ChatChoicePickerPrompt(
      title: picker.title,
      subtitle: picker.subtitle,
      isOffer: picker.isOffer,
      choices: picker.choices
          .map(
            (option) => ChatChoicePickerOption(
              value: option.value,
              label: option.label,
              isCurrent: option.isCurrent,
            ),
          )
          .toList(growable: false),
    );
  }

  ChatSlashConfirmPrompt _mapSlashConfirmPrompt(RpcSlashConfirmPrompt confirm) {
    return ChatSlashConfirmPrompt(
      title: confirm.title,
      message: confirm.message,
      actions: confirm.actions.map(_mapPromptAction).toList(growable: false),
    );
  }

  ChatPromptAction _mapPromptAction(RpcPromptAction action) {
    return ChatPromptAction(
      label: action.label,
      choice: action.choice,
      style: _mapPromptActionStyle(action.style),
    );
  }

  ChatPromptActionStyle _mapPromptActionStyle(RpcPromptActionStyle style) {
    return switch (style) {
      RpcPromptActionStyle.primary => ChatPromptActionStyle.primary,
      RpcPromptActionStyle.secondary => ChatPromptActionStyle.secondary,
      RpcPromptActionStyle.danger => ChatPromptActionStyle.danger,
    };
  }

  ChatConversationEvent? _mapConversationEvent(ConversationServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    return ChatConversationEvent(
      conversationId: event.conversationId,
      action: switch (event.action) {
        RpcConversationAction.updated => ChatConversationAction.updated,
        RpcConversationAction.deleted => ChatConversationAction.deleted,
      },
      timestamp: fromUtcEpochMs(event.timestampMs),
      title: event.title,
      emoji: event.emoji,
      latestMessageId: event.latestMessageId,
      updatedAt: event.updatedAtMs == null
          ? null
          : fromUtcEpochMs(event.updatedAtMs!),
    );
  }

  ChatDeltaEvent? _mapDeltaEvent(DeltaServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    return ChatDeltaEvent(
      conversationId: event.conversationId,
      delta: event.delta,
      reset: event.reset,
    );
  }

  ChatStepEvent? _mapStepEvent(StepServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    final step = _mapActivityStep(event.step);
    if (step == null) {
      return null;
    }
    return ChatStepEvent(conversationId: event.conversationId, step: step);
  }

  ActivityStep? _mapActivityStep(RpcActivityStep step) {
    if (step.stepId.trim().isEmpty) {
      return null;
    }
    return ActivityStep(
      stepId: step.stepId,
      kind: switch (step.kind) {
        RpcStepKind.thought => ActivityStepKind.thought,
        RpcStepKind.tool => ActivityStepKind.tool,
        RpcStepKind.status => ActivityStepKind.status,
      },
      status: switch (step.status) {
        RpcStepStatus.running => ActivityStepStatus.running,
        RpcStepStatus.completed => ActivityStepStatus.completed,
        RpcStepStatus.failed => ActivityStepStatus.failed,
      },
      durationMs: step.durationMs,
      text: step.text,
      toolName: step.toolName,
      arguments: step.arguments,
      result: step.result,
      error: step.error,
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
      eventId: event.eventId,
      conversationId: event.conversationId,
      status: switch (event.status) {
        RpcTurnStatus.started => ChatTurnStatus.started,
        RpcTurnStatus.finished => ChatTurnStatus.finished,
        RpcTurnStatus.stopped => ChatTurnStatus.stopped,
        RpcTurnStatus.failed => ChatTurnStatus.failed,
      },
      clientMessageId: clientMessageId,
      error: event.error,
    );
  }

  ChatIncomingMessageEvent? _mapMessageEvent(MessageServerEvent event) {
    if (!isValidConversationId(event.conversationId)) {
      return null;
    }
    final incoming = _mapMessage(event.conversationId, event.message);
    return incoming == null
        ? null
        : ChatIncomingMessageEvent(incoming, eventId: event.eventId);
  }

  IncomingChatMessage? _mapMessage(String conversationId, RpcMessage message) {
    final clientMessageId = message.clientMessageId;
    if (clientMessageId != null && !isValidClientMessageId(clientMessageId)) {
      return null;
    }
    return IncomingChatMessage(
      conversationId: conversationId,
      serverMessageId: message.messageId,
      clientMessageId: clientMessageId,
      role: _mapMessageRole(message.role),
      mergedClientMessageIds: message.mergedClientMessageIds,
      steeringParts:
          message.role == RpcMessageRole.user && message.attachments.isEmpty
          ? _splitSteers(message.content, message.steeringLines)
          : const [],
      spokenLines: message.spokenLines,
      content: message.content,
      createdAt: fromUtcEpochMs(message.timestampMs),
      steps: message.steps?.map(_mapActivityStep).nonNulls.toList(),
      attachments: message.attachments,
      isUnfinished: message.isUnfinished,
    );
  }

  List<String> _splitSteers(String content, List<int> lines) {
    if (lines.isEmpty) return const [];
    final parts = <String>[];
    var start = 0;
    var end = -1;
    for (final count in lines) {
      if (count < 1) return const [];
      for (var line = 0; line < count; line++) {
        end = content.indexOf('\n', end + 1);
        if (end < 0) return const [];
      }
      parts.add(content.substring(start, end));
      start = end + 1;
    }
    return parts..add(content.substring(start));
  }

  ChatMessageRole _mapMessageRole(RpcMessageRole role) {
    return switch (role) {
      RpcMessageRole.user => ChatMessageRole.user,
      RpcMessageRole.assistant => ChatMessageRole.assistant,
    };
  }

  Future<void> _closeSession(ApolloRpcClient closed) async {
    if (!identical(_session, closed)) {
      return;
    }
    await _closeActiveSession();
  }

  Future<void> _closeActiveSession() async {
    final session = _session;
    final eventsCancelled = _sessionEventsSub?.cancel();
    _pushChannel = null;
    _session = null;
    _sessionEventsSub = null;
    _setConnectionState(ChatGatewayConnectionState.disconnected);
    await eventsCancelled;
    if (session != null) {
      await _ignoreCloseErrors(session.close());
    }
  }

  void _setConnectionState(ChatGatewayConnectionState next) {
    if (_connectionState == next) {
      return;
    }
    _connectionState = next;
    _connectionController.add(next);
  }
}

final class const _RpcPushChannel(final ApolloRpcClient _session)
    implements PushChannel {
  @override
  Future<bool> beginPush({required String fid, required String requestId}) =>
      _call(_session.beginPush(fid: fid, requestId: requestId));

  @override
  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  }) => _call(
    _session.confirmPush(fid: fid, requestId: requestId, challenge: challenge),
  );

  @override
  Future<void> clearPush() => _call(_session.clearPush());

  Future<T> _call<T>(Future<T> operation) async {
    try {
      return await operation;
    } on UnauthorizedRpcException catch (error) {
      throw ChatUnauthorizedException(error.message);
    } on ApolloRpcException catch (error) {
      throw ChatGatewayUnavailableException(error.message);
    }
  }
}

String? _nonBlank(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

ChatGatewayUnavailableException _unavailable(ApolloRpcException error) {
  final isRelay =
      error is RpcTransportException &&
      !isHermesUnavailableRelayCloseCode(error.errorCode);
  return ChatGatewayUnavailableException(
    error.message,
    reason: isRelay
        ? ChatUnreachableReason.relay
        : ChatUnreachableReason.hermes,
  );
}

Future<void> _ignoreCloseErrors(Future<void> future) async {
  try {
    await future;
  } on Object {
    return;
  }
}
