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

SyncSnapshot syncSnapshotFromWire(SyncResult wire) {
  return SyncSnapshot(
    conversations: wire.conversations
        .map(conversationSummaryFromWire)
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

RpcHistoryMessage historyMessageFromWire(HistoryMessageWire wire) {
  return RpcHistoryMessage(
    messageId: wire.messageId,
    role: _messageRoleFromWire(wire.role),
    content: wire.content,
    timestampMs: wire.timestampMs,
    clientMessageId: wire.clientMessageId,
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
    rpcEventConversation => _tryParseJson(
      parsed,
      (json) => conversationServerEventFromWire(
        ConversationEventParams.fromJson(json),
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
  T Function(Map<String, dynamic> json) parse,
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
