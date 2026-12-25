import 'dart:async';
import 'dart:typed_data';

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
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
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
  PushChannel? _pushChannel;
  StreamSubscription<RpcServerEvent>? _sessionEventsSub;
  Future<void>? _pendingConnect;
  String? _conversationId;
  Set<String> _previews = const {};
  String? _screenConversationId;
  bool _canControlPhone = false;
  String? _tellingConversationId;
  bool _awaitingReply = false;

  /// Null while the phone isn't connected to Hermes.
  ApolloRpcClient? get rpcClient => _session?.client;

  @override
  void setAwaitingReply({required bool awaiting}) {
    _awaitingReply = awaiting;
    _session?.client.setAwaitingReply(awaiting: awaiting);
  }

  @override
  void checkConnection() => _session?.client.checkConnection();

  @override
  void setVisibility({
    required String? conversationId,
    required Set<String> previews,
    String? screenConversationId,
    bool canControlPhone = false,
    String? tellingConversationId,
  }) {
    _conversationId = conversationId;
    _previews = previews;
    _screenConversationId = screenConversationId;
    _canControlPhone = canControlPhone;
    _tellingConversationId = tellingConversationId;
    _session?.client.setVisibility(
      conversationId: conversationId,
      previews: previews,
      screenConversationId: screenConversationId,
      canControlPhone: canControlPhone,
      tellingConversationId: tellingConversationId,
    );
  }

  @override
  Future<bool> shareScreen(String requestId, SharedScreen screen) =>
      _answerRequest((client) => client.shareScreen(requestId, screen));

  @override
  Future<bool> refuseScreen(String requestId, ScreenCaptureFailure reason) =>
      _answerRequest((client) => client.refuseScreen(requestId, reason));

  @override
  Future<bool> reportPhoneAction(String requestId, PhoneActionResult result) =>
      _answerRequest((client) => client.reportPhoneAction(requestId, result));

  @override
  Future<bool> reportPhoneFailure(
    String requestId,
    PhoneControlFailure failure,
  ) =>
      _answerRequest((client) => client.reportPhoneFailure(requestId, failure));

  Future<bool> _answerRequest(
    Future<bool> Function(ApolloRpcClient client) answer,
  ) async {
    if (_session == null) {
      throw const ChatGatewayUnavailableException('Not connected to Hermes');
    }
    return await _runSessionCall((session) async {
      try {
        return await answer(session.client);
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
  bool get canStartLive => _session?.helloInfo.canStartLive ?? false;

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
  }) {
    return _runSessionCall((session) async {
      final SendReceipt receipt;
      try {
        receipt = await session.client.send(
          conversationId: conversationId,
          clientMessageId: clientMessageId,
          text: text,
          inboxCardId: inboxCardId,
          attachments: attachments,
          canShowScreen: canShowScreen,
          canControlPhone: canControlPhone,
          fromLive: fromLive,
          callContext: callContext,
          spokenLines: spokenLines,
          resumeUpload: resumeUpload,
        );
      } on NotFoundRpcException catch (error) {
        if (inboxCardId == null) rethrow;
        throw ChatSendRejectedException(error.message);
      } on ConflictRpcException catch (error) {
        throw ChatSendRejectedException(error.message);
      }
      return ChatSendReceipt(
        conversationId: receipt.conversationId,
        clientMessageId: receipt.clientMessageId,
        deduplicated: receipt.deduplicated,
        pending: receipt.pending,
        attachments: receipt.attachments,
      );
    });
  }

  @override
  Future<bool> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
  }) => _runSessionCall(
    (session) => session.client.addSpokenLines(
      conversationId: conversationId,
      lines: lines,
    ),
  );

  @override
  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  }) => _runSessionCall(
    (session) => session.client.cancelQueued(
      conversationId: conversationId,
      clientMessageId: clientMessageId,
    ),
  );

  @override
  Future<String> downloadAttachment(
    ChatAttachment attachment, {
    required int offset,
    required Future<void> Function(Uint8List) write,
  }) async {
    var received = offset;
    var stalledAttempts = 0;
    while (true) {
      final resumedAt = received;
      ConnectedGateway? attempted;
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
    required void Function(ConnectedGateway) onSession,
    required Future<void> Function(Uint8List) write,
  }) {
    return _runSessionCall((session) async {
      onSession(session);
      try {
        return await session.client.downloadAttachment(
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
    (session) => session.client.readConversation(
      conversationId: conversationId,
      throughId: throughId,
    ),
  );

  @override
  Future<void> readInbox({required int throughId}) => _runSessionCall(
    (session) => session.client.readInbox(throughId: throughId),
  );

  @override
  Future<void> acknowledge({required String eventId, bool isSeen = true}) =>
      _runSessionCall(
        (session) => session.client.ack(eventId: eventId, isSeen: isSeen),
      );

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
  Future<ChatRespondReceipt> respondToPrompt({
    required String promptId,
    required String conversationId,
    String? choice,
    List<String>? choices,
    String? provider,
    String? text,
    bool skip = false,
    bool cancel = false,
  }) {
    return _runSessionCall((session) async {
      final receipt = await session.client.respond(
        promptId: promptId,
        conversationId: conversationId,
        choice: choice,
        choices: choices,
        provider: provider,
        text: text,
        skip: skip,
        cancel: cancel,
      );
      return ChatRespondReceipt(
        promptId: receipt.promptId,
        conversationId: receipt.conversationId,
        accepted: receipt.accepted,
        reason: _mapPromptCloseReason(receipt.reason),
      );
    });
  }

  @override
  Future<ChatSyncSnapshot> sync({
    int inboxRevision = 0,
    String? conversationCursor,
    List<String> knownPromptIds = const [],
    int? continuation,
  }) {
    return _runSessionCall((session) async {
      final snapshot = await session.client.sync(
        inboxRevision: inboxRevision,
        conversationCursor: conversationCursor,
        knownPromptIds: knownPromptIds,
        continuation: continuation,
      );
      final summaries = <ChatConversationSummary>[];
      for (final item in snapshot.conversations) {
        if (!isValidConversationId(item.conversationId)) {
          continue;
        }
        summaries.add(
          ChatConversationSummary(
            conversationId: item.conversationId,
            title: item.title,
            emoji: item.emoji,
            titleSource: _mapTitleSource(item.titleSource),
            latestMessageId: item.latestMessageId,
            latestMessagePreview: item.latestMessagePreview,
            lastReadMessageId: item.lastReadMessageId,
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
      final prompts = <ChatActivePrompt>[
        for (final prompt in snapshot.prompts) ?_mapActivePrompt(prompt),
      ];
      return ChatSyncSnapshot(
        conversationCursor: snapshot.conversationCursor,
        inboxRevision: snapshot.inboxRevision,
        resetConversations: snapshot.resetConversations,
        continuation: snapshot.continuation,
        deletedConversationIds: snapshot.deletedConversationIds,
        closedPromptIds: snapshot.closedPromptIds,
        conversations: summaries,
        prompts: prompts,
        inbox: snapshot.inbox,
      );
    });
  }

  @override
  Future<List<SlashCommand>> fetchCommands() {
    return _runSessionCall((session) async {
      final commands = await session.client.commands();
      return commands
          .map(
            (command) => SlashCommand(
              name: command.name,
              description: command.description,
              aliases: command.aliases,
              argsHint: command.argsHint,
              category: command.category,
              subcommands: command.subcommands,
            ),
          )
          .toList(growable: false);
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

  @override
  Future<ChatHistoryPage> fetchHistory({
    required String conversationId,
    int? afterId,
    int? beforeId,
    int? limit,
    String? fingerprint,
  }) {
    return _runSessionCall((session) async {
      final page = await session.client.history(
        conversationId: conversationId,
        afterId: afterId,
        beforeId: beforeId,
        limit: limit,
        fingerprint: fingerprint,
      );
      final messages = <IncomingChatMessage>[];
      for (final item in page.messages) {
        final mapped = _buildIncomingMessage(
          conversationId: page.conversationId,
          serverMessageId: item.messageId,
          clientMessageId: item.clientMessageId,
          mergedClientMessageIds: item.mergedClientMessageIds,
          steeringLines: item.steeringLines,
          spokenLines: item.spokenLines,
          role: item.role,
          content: item.content,
          timestampMs: item.timestampMs,
          steps: item.steps,
          attachments: item.attachments,
        );
        if (mapped != null) {
          messages.add(mapped);
        }
      }
      return ChatHistoryPage(
        conversationId: page.conversationId,
        messages: messages,
        hasMore: page.hasMore,
        unchanged: page.unchanged,
        fingerprint: page.fingerprint,
      );
    });
  }

  @override
  Future<MessageMatchPage> searchMessages(String query, {int? beforeId}) =>
      _runSessionCall(
        (session) => session.client.search(query, beforeId: beforeId),
      );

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
    } on RpcTransportException catch (error) {
      await _closeSession(session);
      throw ChatGatewayUnavailableException(
        error.message,
        reason: _classifyTransportUnreachableReason(error),
      );
    } on ApolloRpcException catch (error) {
      await _closeSession(session);
      throw ChatGatewayUnavailableException(error.message);
    } on NoiseSessionException catch (error) {
      await _closeSession(session);
      throw ChatGatewayUnavailableException(error.message);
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
    final inFlight = _pendingConnect;
    if (inFlight != null) {
      await inFlight;
      return;
    }

    final target = _target;
    if (target == null) {
      throw const ChatGatewayUnavailableException('No paired gateway attached');
    }

    final connectFuture = _openSession(target, syncFrom);
    _pendingConnect = connectFuture;
    try {
      await connectFuture;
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
          deviceId: target.deviceId,
          relayPassword: target.relayPassword,
        ),
        psk: target.deviceSecret,
        remoteStaticPublicKey: target.pluginPublicKey,
        protocolVersion: _protocolVersion,
        syncFrom: syncFrom,
      );
      if (_target != target) {
        await session.close();
        _setConnectionState(ChatGatewayConnectionState.disconnected);
        return;
      }

      _session = session;
      _pushChannel = _RpcPushChannel(session);
      _sessionEventsSub = session.client.events.listen(
        _forwardServerEvent,
        onDone: () => unawaited(_closeSession(session)),
        onError: (_) => unawaited(_closeSession(session)),
      );
      session.client.setAwaitingReply(awaiting: _awaitingReply);
      // Also when nothing is visible, because Hermes may still go by what the
      // connection before this one said.
      session.client.setVisibility(
        conversationId: _conversationId,
        previews: _previews,
        screenConversationId: _screenConversationId,
        canControlPhone: _canControlPhone,
        tellingConversationId: _tellingConversationId,
      );
      _setConnectionState(ChatGatewayConnectionState.connected);
    } on UnauthorizedRpcException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatUnauthorizedException(error.message);
    } on UnsupportedProtocolVersionException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatVersionMismatchException(
        error.message,
        mismatch: ProtocolMismatch.unsupported(
          error,
          appProtocolVersion: _protocolVersion,
        ),
      );
    } on GatewayUnavailableRpcException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatGatewayUnavailableException(error.message);
    } on RpcTransportException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatGatewayUnavailableException(
        error.message,
        reason: _classifyTransportUnreachableReason(error),
      );
    } on NoiseSessionException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatGatewayUnavailableException(error.message);
    } on ApolloRpcException catch (error) {
      _setConnectionState(ChatGatewayConnectionState.disconnected);
      throw ChatGatewayUnavailableException(error.message);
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
      PromptClosedServerEvent() => _mapPromptClosedEvent(event),
      ScreenRequestServerEvent() =>
        isValidConversationId(event.conversationId)
            ? ChatScreenRequestEvent(
                requestId: event.requestId,
                conversationId: event.conversationId,
                picture: event.picture,
                elements: event.elements,
              )
            : null,
      PhoneActionServerEvent() =>
        isValidConversationId(event.conversationId)
            ? ChatPhoneActionEvent(
                requestId: event.requestId,
                conversationId: event.conversationId,
                action: event.action,
              )
            : null,
      UnknownServerEvent() => null,
    };
  }

  ChatPromptEvent? _mapPromptEvent(PromptServerEvent event) {
    final mapped = _mapActivePrompt(event.prompt);
    return mapped == null
        ? null
        : ChatPromptEvent(mapped, eventId: event.eventId);
  }

  ChatPromptClosedEvent? _mapPromptClosedEvent(PromptClosedServerEvent event) {
    if (!isValidConversationId(event.conversationId) ||
        !isValidPromptId(event.promptId)) {
      return null;
    }
    return ChatPromptClosedEvent(
      promptId: event.promptId,
      conversationId: event.conversationId,
      kind: _mapPromptKind(event.kind),
      reason: _mapPromptCloseReason(event.reason),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        event.timestampMs,
        isUtc: true,
      ),
    );
  }

  ChatActivePrompt? _mapActivePrompt(RpcActivePrompt prompt) {
    if (!isValidConversationId(prompt.conversationId) ||
        !isValidPromptId(prompt.promptId)) {
      return null;
    }
    final timestamp = DateTime.fromMillisecondsSinceEpoch(
      prompt.timestampMs,
      isUtc: true,
    );
    return switch (prompt.kind) {
      RpcPromptKind.question => switch (prompt.question) {
        final question? => ChatActivePrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          kind: ChatPromptKind.question,
          timestamp: timestamp,
          question: _mapQuestionPrompt(question),
        ),
        null => null,
      },
      RpcPromptKind.approval => switch (prompt.approval) {
        final approval? => ChatActivePrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          kind: ChatPromptKind.approval,
          timestamp: timestamp,
          approval: _mapApprovalPrompt(approval),
        ),
        null => null,
      },
      RpcPromptKind.modelPicker => switch (prompt.modelPicker) {
        final picker? => ChatActivePrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          kind: ChatPromptKind.modelPicker,
          timestamp: timestamp,
          modelPicker: _mapModelPickerPrompt(picker),
        ),
        null => null,
      },
      RpcPromptKind.choicePicker => switch (prompt.choicePicker) {
        final picker? => ChatActivePrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          kind: ChatPromptKind.choicePicker,
          timestamp: timestamp,
          choicePicker: _mapChoicePickerPrompt(picker),
        ),
        null => null,
      },
      RpcPromptKind.slashConfirm => switch (prompt.slashConfirm) {
        final confirm? => ChatActivePrompt(
          promptId: prompt.promptId,
          conversationId: prompt.conversationId,
          kind: ChatPromptKind.slashConfirm,
          timestamp: timestamp,
          slashConfirm: _mapSlashConfirmPrompt(confirm),
        ),
        null => null,
      },
    };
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
      allowFreeText: question.allowFreeText,
      allowSkip: question.allowSkip,
    );
  }

  ChatApprovalPrompt _mapApprovalPrompt(RpcApprovalPrompt approval) {
    return ChatApprovalPrompt(
      command: approval.command,
      reason: approval.reason,
      actions: approval.actions
          .map(
            (action) => ChatApprovalAction(
              label: action.label,
              choice: action.choice,
              style: _mapPromptActionStyle(action.style),
            ),
          )
          .toList(growable: false),
      timeoutSeconds: approval.timeoutSeconds,
    );
  }

  ChatModelPickerPrompt _mapModelPickerPrompt(RpcModelPickerPrompt picker) {
    return ChatModelPickerPrompt(
      currentModel: picker.currentModel,
      currentProvider: picker.currentProvider,
      currentProviderName: picker.currentProviderName,
      timeoutSeconds: picker.timeoutSeconds,
      providers: picker.providers
          .map(
            (provider) => ChatModelPickerProvider(
              slug: provider.slug,
              name: provider.name,
              isCurrent: provider.isCurrent,
              totalModels: provider.totalModels,
              planLine: provider.planLine,
              models: provider.models
                  .map(
                    (model) => ChatModelPickerModel(
                      modelId: model.modelId,
                      label: model.label,
                      isCurrent: model.isCurrent,
                      usageBadge: model.usageBadge,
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
      allowCancel: picker.allowCancel,
      isOffer: picker.isOffer,
      timeoutSeconds: picker.timeoutSeconds,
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
      timeoutSeconds: confirm.timeoutSeconds,
      actions: confirm.actions
          .map(
            (action) => ChatSlashConfirmAction(
              label: action.label,
              choice: action.choice,
              style: _mapPromptActionStyle(action.style),
            ),
          )
          .toList(growable: false),
    );
  }

  ChatPromptKind _mapPromptKind(RpcPromptKind kind) {
    return switch (kind) {
      RpcPromptKind.question => ChatPromptKind.question,
      RpcPromptKind.approval => ChatPromptKind.approval,
      RpcPromptKind.modelPicker => ChatPromptKind.modelPicker,
      RpcPromptKind.choicePicker => ChatPromptKind.choicePicker,
      RpcPromptKind.slashConfirm => ChatPromptKind.slashConfirm,
    };
  }

  ChatPromptActionStyle _mapPromptActionStyle(RpcPromptActionStyle style) {
    return switch (style) {
      RpcPromptActionStyle.primary => ChatPromptActionStyle.primary,
      RpcPromptActionStyle.secondary => ChatPromptActionStyle.secondary,
      RpcPromptActionStyle.danger => ChatPromptActionStyle.danger,
    };
  }

  ChatPromptCloseReason _mapPromptCloseReason(RpcPromptCloseReason reason) {
    return switch (reason) {
      RpcPromptCloseReason.answered => ChatPromptCloseReason.answered,
      RpcPromptCloseReason.skipped => ChatPromptCloseReason.skipped,
      RpcPromptCloseReason.timedOut => ChatPromptCloseReason.timedOut,
      RpcPromptCloseReason.cancelled => ChatPromptCloseReason.cancelled,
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
      emoji: event.emoji,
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
      },
      status: switch (step.status) {
        RpcStepStatus.running => ActivityStepStatus.running,
        RpcStepStatus.completed => ActivityStepStatus.completed,
        RpcStepStatus.failed => ActivityStepStatus.failed,
      },
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        step.timestampMs,
        isUtc: true,
      ),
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
    final incoming = _buildIncomingMessage(
      conversationId: event.conversationId,
      serverMessageId: event.messageId,
      steps: event.steps,
      clientMessageId: event.clientMessageId,
      mergedClientMessageIds: event.mergedClientMessageIds,
      steeringLines: event.steeringLines,
      spokenLines: event.spokenLines,
      role: event.role,
      content: event.content,
      timestampMs: event.timestampMs,
      attachments: event.attachments,
    );
    return incoming == null
        ? null
        : ChatIncomingMessageEvent(incoming, eventId: event.eventId);
  }

  IncomingChatMessage? _buildIncomingMessage({
    required String conversationId,
    required int? serverMessageId,
    required String? clientMessageId,
    required RpcMessageRole role,
    required List<String> mergedClientMessageIds,
    required List<int> steeringLines,
    required List<SpokenLine> spokenLines,
    required String content,
    required int timestampMs,
    required List<ChatAttachment> attachments,
    List<RpcActivityStep>? steps,
  }) {
    if (clientMessageId != null && !isValidClientMessageId(clientMessageId)) {
      return null;
    }
    List<ActivityStep>? mappedSteps;
    if (steps != null) {
      mappedSteps = <ActivityStep>[
        for (final step in steps) ?_mapActivityStep(step),
      ];
    }
    return IncomingChatMessage(
      conversationId: conversationId,
      serverMessageId: serverMessageId,
      clientMessageId: clientMessageId,
      role: _mapMessageRole(role),
      mergedClientMessageIds: mergedClientMessageIds,
      steeringParts: role == RpcMessageRole.user && attachments.isEmpty
          ? _splitSteers(content, steeringLines)
          : const [],
      spokenLines: spokenLines,
      content: content,
      createdAt: DateTime.fromMillisecondsSinceEpoch(timestampMs, isUtc: true),
      steps: mappedSteps,
      attachments: attachments,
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

  Future<void> _closeSession(ConnectedGateway closed) async {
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

final class _RpcPushChannel implements PushChannel {
  const new(this._session);

  final ConnectedGateway _session;

  @override
  Future<bool> beginPush({required String fid, required String requestId}) =>
      _call(_session.client.beginPush(fid: fid, requestId: requestId));

  @override
  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  }) => _call(
    _session.client.confirmPush(
      fid: fid,
      requestId: requestId,
      challenge: challenge,
    ),
  );

  @override
  Future<void> clearPush() => _call(_session.client.clearPush());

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

ChatUnreachableReason _classifyTransportUnreachableReason(
  RpcTransportException error,
) {
  return isHermesUnavailableRelayCloseCode(error.errorCode)
      ? ChatUnreachableReason.hermes
      : ChatUnreachableReason.relay;
}

Future<void> _ignoreCloseErrors(Future<void> future) async {
  try {
    await future;
  } on Object {
    return;
  }
}
