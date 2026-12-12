import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:json_rpc_2/error_code.dart' as json_rpc_error_code;

const _reasonUnsupportedProtocolVersion = 'unsupported_protocol_version';
const _reasonPairingUnavailable = 'pairing_unavailable';
const _reasonPairingExpired = 'pairing_expired';
const _reasonUnauthorized = 'unauthorized';
const _reasonGatewayUnavailable = 'gateway_unavailable';
const _reasonNotFound = 'not_found';
const _reasonConflict = 'conflict';
const _reasonInvalidParams = 'invalid_params';

Map<String, dynamic>? tryAsStringKeyedMap(Object? value) {
  if (value is! Map) {
    return null;
  }
  final normalized = <String, dynamic>{};
  for (final entry in value.entries) {
    final key = entry.key;
    if (key is! String) {
      return null;
    }
    normalized[key] = entry.value;
  }
  return normalized;
}

HelloInfo helloInfoFromWire(HelloResult wire) {
  return HelloInfo(
    protocolVersion: wire.protocolVersion,
    pluginVersion: wire.pluginVersion,
    minProtocolVersion: wire.minProtocolVersion,
    maxProtocolVersion: wire.maxProtocolVersion,
  );
}

PairCredentials pairCredentialsFromWire(PairResult wire) {
  return PairCredentials(
    deviceId: wire.deviceId,
    deviceSecret: wire.deviceSecret,
    previewKey: wire.previewKey,
  );
}

SendReceipt sendReceiptFromWire(SendResult wire) {
  return SendReceipt(
    conversationId: wire.conversationId,
    clientMessageId: wire.clientMessageId,
    deduplicated: wire.deduplicated,
  );
}

StopReceipt stopReceiptFromWire(StopResult wire) {
  return StopReceipt(
    conversationId: wire.conversationId,
    stopped: wire.stopped,
  );
}

RpcConversationTitleSource _titleSourceFromWire(WireTitleSource source) {
  return switch (source) {
    WireTitleSource.DERIVED => RpcConversationTitleSource.derived,
    WireTitleSource.LLM => RpcConversationTitleSource.llm,
    WireTitleSource.USER => RpcConversationTitleSource.user,
  };
}

RpcConversationSummary conversationSummaryFromWire(
  ConversationSummaryWire wire,
) {
  return RpcConversationSummary(
    conversationId: wire.conversationId,
    title: wire.title,
    titleSource: wire.titleSource == null
        ? null
        : _titleSourceFromWire(wire.titleSource!),
    latestMessageId: wire.latestMessageId,
    createdAtMs: wire.createdAtMs,
    updatedAtMs: wire.updatedAtMs,
  );
}

RpcPromptKind? _tryPromptKindFromWire(WirePromptKind kind) {
  return switch (kind) {
    WirePromptKind.QUESTION => RpcPromptKind.question,
    WirePromptKind.APPROVAL => RpcPromptKind.approval,
    WirePromptKind.MODEL_PICKER ||
    WirePromptKind.CHOICE_PICKER ||
    WirePromptKind.SLASH_CONFIRM => null,
  };
}

RpcPromptActionStyle _promptActionStyleFromWire(WirePromptActionStyle style) {
  return switch (style) {
    WirePromptActionStyle.PRIMARY => RpcPromptActionStyle.primary,
    WirePromptActionStyle.SECONDARY => RpcPromptActionStyle.secondary,
    WirePromptActionStyle.DANGER => RpcPromptActionStyle.danger,
  };
}

RpcPromptCloseReason _promptCloseReasonFromWire(WirePromptCloseReason reason) {
  return switch (reason) {
    WirePromptCloseReason.ANSWERED => RpcPromptCloseReason.answered,
    WirePromptCloseReason.SKIPPED => RpcPromptCloseReason.skipped,
    WirePromptCloseReason.TIMED_OUT => RpcPromptCloseReason.timedOut,
    WirePromptCloseReason.CANCELLED => RpcPromptCloseReason.cancelled,
  };
}

RpcQuestionPrompt _questionPromptFromWire(QuestionPromptWire wire) {
  return RpcQuestionPrompt(
    question: wire.question,
    choices: wire.choices
        .map(
          (choice) => RpcPromptChoice(
            label: choice.label,
            recommended: choice.recommended,
          ),
        )
        .toList(growable: false),
    multiSelect: wire.multiSelect,
    allowFreeText: wire.allowFreeText,
    allowSkip: wire.allowSkip,
  );
}

RpcApprovalPrompt _approvalPromptFromWire(ApprovalPromptWire wire) {
  return RpcApprovalPrompt(
    command: wire.command,
    reason: wire.reason,
    actions: wire.actions
        .map(
          (action) => RpcApprovalAction(
            label: action.label,
            choice: action.choice,
            style: _promptActionStyleFromWire(action.style),
          ),
        )
        .toList(growable: false),
    smartDenied: wire.smartDenied,
    timeoutSeconds: wire.timeoutSeconds,
  );
}

RpcActivePrompt? activePromptFromWire(PromptEventParams wire) {
  final kind = _tryPromptKindFromWire(wire.kind);
  if (kind == null) {
    return null;
  }
  return RpcActivePrompt(
    promptId: wire.promptId,
    conversationId: wire.conversationId,
    kind: kind,
    timestampMs: wire.timestampMs,
    question: wire.question == null
        ? null
        : _questionPromptFromWire(wire.question!),
    approval: wire.approval == null
        ? null
        : _approvalPromptFromWire(wire.approval!),
  );
}

PromptServerEvent? promptServerEventFromWire(PromptEventParams wire) {
  final prompt = activePromptFromWire(wire);
  if (prompt == null) {
    return null;
  }
  return PromptServerEvent(prompt: prompt);
}

PromptClosedServerEvent? promptClosedServerEventFromWire(
  PromptClosedEventParams wire,
) {
  final kind = _tryPromptKindFromWire(wire.kind);
  if (kind == null) {
    return null;
  }
  return PromptClosedServerEvent(
    promptId: wire.promptId,
    conversationId: wire.conversationId,
    kind: kind,
    reason: _promptCloseReasonFromWire(wire.reason),
    timestampMs: wire.timestampMs,
  );
}

Map<String, dynamic> respondParamsToWireJson({
  required String promptId,
  required String conversationId,
  String? choice,
  List<String>? choices,
  String? provider,
  String? text,
  bool skip = false,
  bool cancel = false,
}) {
  final wire = RespondParams(
    promptId: promptId,
    conversationId: conversationId,
    choice: choice,
    choices: choices,
    provider: provider,
    text: text,
    skip: skip,
    cancel: cancel,
  ).toJson();
  if (choices == null) {
    wire['choices'] = null;
  }
  return wire;
}

RespondReceipt respondReceiptFromWire(RespondResult wire) {
  return RespondReceipt(
    promptId: wire.promptId,
    conversationId: wire.conversationId,
    accepted: wire.accepted,
    reason: _promptCloseReasonFromWire(wire.reason),
  );
}

SyncSnapshot syncSnapshotFromWire(SyncResult wire) {
  return SyncSnapshot(
    conversations: wire.conversations
        .map(conversationSummaryFromWire)
        .toList(growable: false),
    prompts: wire.prompts
        .map(activePromptFromWire)
        .whereType<RpcActivePrompt>()
        .toList(growable: false),
  );
}

RenameReceipt renameReceiptFromWire(RenameResult wire) {
  return RenameReceipt(
    conversationId: wire.conversationId,
    title: wire.title,
    titleSource: _titleSourceFromWire(wire.titleSource),
  );
}

DeleteReceipt deleteReceiptFromWire(DeleteResult wire) {
  return DeleteReceipt(
    conversationId: wire.conversationId,
    deleted: wire.deleted,
  );
}

RpcMessageRole _messageRoleFromWire(WireMessageRole role) {
  return switch (role) {
    WireMessageRole.USER => RpcMessageRole.user,
    WireMessageRole.ASSISTANT => RpcMessageRole.assistant,
  };
}

RpcStepKind _stepKindFromWire(WireStepKind kind) {
  return switch (kind) {
    WireStepKind.THOUGHT => RpcStepKind.thought,
    WireStepKind.TOOL => RpcStepKind.tool,
  };
}

RpcStepStatus _stepStatusFromWire(WireStepStatus status) {
  return switch (status) {
    WireStepStatus.RUNNING => RpcStepStatus.running,
    WireStepStatus.COMPLETED => RpcStepStatus.completed,
    WireStepStatus.FAILED => RpcStepStatus.failed,
  };
}

RpcActivityStep activityStepFromWire(ActivityStepWire wire) {
  return RpcActivityStep(
    stepId: wire.stepId,
    kind: _stepKindFromWire(wire.kind),
    status: _stepStatusFromWire(wire.status),
    timestampMs: wire.timestampMs,
    durationMs: wire.durationMs,
    text: wire.text,
    toolName: wire.toolName,
    arguments: wire.arguments,
    result: wire.result,
    error: wire.error,
  );
}

RpcHistoryMessage historyMessageFromWire(HistoryMessageWire wire) {
  return RpcHistoryMessage(
    messageId: wire.messageId,
    role: _messageRoleFromWire(wire.role),
    content: wire.content,
    timestampMs: wire.timestampMs,
    clientMessageId: wire.clientMessageId,
    steps: wire.steps.map(activityStepFromWire).toList(growable: false),
  );
}

RpcHistoryPage historyPageFromWire(HistoryResult wire) {
  return RpcHistoryPage(
    conversationId: wire.conversationId,
    messages: wire.messages.map(historyMessageFromWire).toList(growable: false),
    hasMore: wire.hasMore,
    unchanged: wire.unchanged,
    fingerprint: wire.fingerprint,
  );
}

ConversationServerEvent conversationServerEventFromWire(
  ConversationEventParams wire,
) {
  return ConversationServerEvent(
    conversationId: wire.conversationId,
    action: switch (wire.action) {
      WireConversationAction.CREATED => RpcConversationAction.created,
      WireConversationAction.UPDATED => RpcConversationAction.updated,
      WireConversationAction.DELETED => RpcConversationAction.deleted,
    },
    timestampMs: wire.timestampMs,
    title: wire.title,
    titleSource: wire.titleSource == null
        ? null
        : _titleSourceFromWire(wire.titleSource!),
    latestMessageId: wire.latestMessageId,
    createdAtMs: wire.createdAtMs,
    updatedAtMs: wire.updatedAtMs,
  );
}

TurnServerEvent turnServerEventFromWire(TurnEventParams wire) {
  return TurnServerEvent(
    conversationId: wire.conversationId,
    status: switch (wire.status) {
      WireTurnStatus.STARTED => RpcTurnStatus.started,
      WireTurnStatus.FINISHED => RpcTurnStatus.finished,
      WireTurnStatus.STOPPED => RpcTurnStatus.stopped,
      WireTurnStatus.FAILED => RpcTurnStatus.failed,
    },
    timestampMs: wire.timestampMs,
    clientMessageId: wire.clientMessageId,
    error: wire.error,
  );
}

MessageServerEvent messageServerEventFromWire(MessageEventParams wire) {
  return MessageServerEvent(
    conversationId: wire.conversationId,
    role: _messageRoleFromWire(wire.role),
    content: wire.content,
    timestampMs: wire.timestampMs,
    messageId: wire.messageId,
    clientMessageId: wire.clientMessageId,
  );
}

DeltaServerEvent deltaServerEventFromWire(DeltaEventParams wire) {
  return DeltaServerEvent(
    conversationId: wire.conversationId,
    delta: wire.delta,
    timestampMs: wire.timestampMs,
    reset: wire.reset,
  );
}

StepServerEvent stepServerEventFromWire(StepEventParams wire) {
  return StepServerEvent(
    conversationId: wire.conversationId,
    step: RpcActivityStep(
      stepId: wire.stepId,
      kind: _stepKindFromWire(wire.kind),
      status: _stepStatusFromWire(wire.status),
      timestampMs: wire.timestampMs,
      durationMs: wire.durationMs,
      text: wire.text,
      toolName: wire.toolName,
      arguments: wire.arguments,
      result: wire.result,
      error: wire.error,
    ),
  );
}

RpcServerEvent? tryParseServerEvent({
  required String method,
  required Object? rawParams,
}) {
  final parsed = tryAsStringKeyedMap(rawParams);
  return switch (method) {
    rpcEventTurn => _tryParseJson(
      parsed,
      (json) => turnServerEventFromWire(TurnEventParams.fromJson(json)),
    ),
    rpcEventMessage => _tryParseJson(
      parsed,
      (json) => messageServerEventFromWire(MessageEventParams.fromJson(json)),
    ),
    rpcEventDelta => _tryParseJson(
      parsed,
      (json) => deltaServerEventFromWire(DeltaEventParams.fromJson(json)),
    ),
    rpcEventStep => _tryParseJson(
      parsed,
      (json) => stepServerEventFromWire(StepEventParams.fromJson(json)),
    ),
    rpcEventConversation => _tryParseJson(
      parsed,
      (json) => conversationServerEventFromWire(
        ConversationEventParams.fromJson(json),
      ),
    ),
    rpcEventPrompt => _tryParseJson(
      parsed,
      (json) => promptServerEventFromWire(PromptEventParams.fromJson(json)),
    ),
    rpcEventPromptClosed => _tryParseJson(
      parsed,
      (json) => promptClosedServerEventFromWire(
        PromptClosedEventParams.fromJson(json),
      ),
    ),
    _ => UnknownServerEvent(
      method: method,
      params: parsed == null
          ? const <String, Object?>{}
          : Map<String, Object?>.from(parsed),
    ),
  };
}

ApolloRpcException mapRpcErrorToDomain({
  required int code,
  required String message,
  required Object? data,
}) {
  final errorData = _tryParseJson(
    tryAsStringKeyedMap(data),
    RpcErrorData.fromJson,
  );
  if (errorData == null) {
    if (code == json_rpc_error_code.INVALID_PARAMS) {
      return InvalidRpcParamsException(message);
    }
    return RpcTransportException(message, errorCode: code);
  }

  return switch (errorData.reason) {
    _reasonUnsupportedProtocolVersion => UnsupportedProtocolVersionException(
      errorData.details,
      minProtocolVersion: errorData.minProtocolVersion,
      maxProtocolVersion: errorData.maxProtocolVersion,
    ),
    _reasonPairingUnavailable => PairingUnavailableException(errorData.details),
    _reasonPairingExpired => PairingExpiredException(errorData.details),
    _reasonUnauthorized => UnauthorizedRpcException(errorData.details),
    _reasonGatewayUnavailable => GatewayUnavailableRpcException(
      errorData.details,
    ),
    _reasonNotFound => NotFoundRpcException(errorData.details),
    _reasonConflict => ConflictRpcException(errorData.details),
    _reasonInvalidParams => InvalidRpcParamsException(errorData.details),

    _ => RpcTransportException(errorData.details, errorCode: code),
  };
}

T? _tryParseJson<T>(
  Map<String, dynamic>? json,
  T? Function(Map<String, dynamic> json) parse,
) {
  if (json == null) {
    return null;
  }
  try {
    return parse(json);
  } on Object {
    return null;
  }
}
