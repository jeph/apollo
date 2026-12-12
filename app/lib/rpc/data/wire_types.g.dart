// To parse this JSON data, do
//
//     final apolloWireSchema = apolloWireSchemaFromJson(jsonString);

import 'dart:convert';

ApolloWireSchema apolloWireSchemaFromJson(String str) =>
    ApolloWireSchema.fromJson(json.decode(str));

String apolloWireSchemaToJson(ApolloWireSchema data) =>
    json.encode(data.toJson());

class ApolloWireSchema {
  final ConversationEventParams conversationEventParams;
  final DeleteParams deleteParams;
  final DeleteResult deleteResult;
  final DeltaEventParams deltaEventParams;
  final HelloParams helloParams;
  final HelloResult helloResult;
  final HistoryParams historyParams;
  final HistoryResult historyResult;
  final MessageEventParams messageEventParams;
  final PairParams pairParams;
  final PairResult pairResult;
  final RenameParams renameParams;
  final RenameResult renameResult;
  final RpcErrorData rpcErrorData;
  final SendParams sendParams;
  final SendResult sendResult;
  final StepEventParams stepEventParams;
  final StopParams stopParams;
  final StopResult stopResult;
  final Map<String, dynamic> syncParams;
  final SyncResult syncResult;
  final TurnEventParams turnEventParams;

  ApolloWireSchema({
    required this.conversationEventParams,
    required this.deleteParams,
    required this.deleteResult,
    required this.deltaEventParams,
    required this.helloParams,
    required this.helloResult,
    required this.historyParams,
    required this.historyResult,
    required this.messageEventParams,
    required this.pairParams,
    required this.pairResult,
    required this.renameParams,
    required this.renameResult,
    required this.rpcErrorData,
    required this.sendParams,
    required this.sendResult,
    required this.stepEventParams,
    required this.stopParams,
    required this.stopResult,
    required this.syncParams,
    required this.syncResult,
    required this.turnEventParams,
  });

  factory ApolloWireSchema.fromJson(Map<String, dynamic> json) =>
      ApolloWireSchema(
        conversationEventParams: ConversationEventParams.fromJson(
          json["conversation_event_params"],
        ),
        deleteParams: DeleteParams.fromJson(json["delete_params"]),
        deleteResult: DeleteResult.fromJson(json["delete_result"]),
        deltaEventParams: DeltaEventParams.fromJson(json["delta_event_params"]),
        helloParams: HelloParams.fromJson(json["hello_params"]),
        helloResult: HelloResult.fromJson(json["hello_result"]),
        historyParams: HistoryParams.fromJson(json["history_params"]),
        historyResult: HistoryResult.fromJson(json["history_result"]),
        messageEventParams: MessageEventParams.fromJson(
          json["message_event_params"],
        ),
        pairParams: PairParams.fromJson(json["pair_params"]),
        pairResult: PairResult.fromJson(json["pair_result"]),
        renameParams: RenameParams.fromJson(json["rename_params"]),
        renameResult: RenameResult.fromJson(json["rename_result"]),
        rpcErrorData: RpcErrorData.fromJson(json["rpc_error_data"]),
        sendParams: SendParams.fromJson(json["send_params"]),
        sendResult: SendResult.fromJson(json["send_result"]),
        stepEventParams: StepEventParams.fromJson(json["step_event_params"]),
        stopParams: StopParams.fromJson(json["stop_params"]),
        stopResult: StopResult.fromJson(json["stop_result"]),
        syncParams: Map.from(json["sync_params"])
            .map((k, v) => MapEntry<String, dynamic>(k, v)),
        syncResult: SyncResult.fromJson(json["sync_result"]),
        turnEventParams: TurnEventParams.fromJson(json["turn_event_params"]),
      );

  Map<String, dynamic> toJson() => {
    "conversation_event_params": conversationEventParams.toJson(),
    "delete_params": deleteParams.toJson(),
    "delete_result": deleteResult.toJson(),
    "delta_event_params": deltaEventParams.toJson(),
    "hello_params": helloParams.toJson(),
    "hello_result": helloResult.toJson(),
    "history_params": historyParams.toJson(),
    "history_result": historyResult.toJson(),
    "message_event_params": messageEventParams.toJson(),
    "pair_params": pairParams.toJson(),
    "pair_result": pairResult.toJson(),
    "rename_params": renameParams.toJson(),
    "rename_result": renameResult.toJson(),
    "rpc_error_data": rpcErrorData.toJson(),
    "send_params": sendParams.toJson(),
    "send_result": sendResult.toJson(),
    "step_event_params": stepEventParams.toJson(),
    "stop_params": stopParams.toJson(),
    "stop_result": stopResult.toJson(),
    "sync_params": Map.from(syncParams)
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
    "sync_result": syncResult.toJson(),
    "turn_event_params": turnEventParams.toJson(),
  };
}

class ConversationEventParams {
  final WireConversationAction action;
  final String conversationId;
  final int? createdAtMs;
  final int? latestMessageId;
  final int timestampMs;
  final String? title;
  final WireTitleSource? titleSource;
  final int? updatedAtMs;

  ConversationEventParams({
    required this.action,
    required this.conversationId,
    required this.createdAtMs,
    required this.latestMessageId,
    required this.timestampMs,
    required this.title,
    required this.titleSource,
    required this.updatedAtMs,
  });

  factory ConversationEventParams.fromJson(Map<String, dynamic> json) =>
      ConversationEventParams(
        action: wireConversationActionValues.map[json["action"]]!,
        conversationId: json["conversation_id"],
        createdAtMs: json["created_at_ms"],
        latestMessageId: json["latest_message_id"],
        timestampMs: json["timestamp_ms"],
        title: json["title"],
        titleSource: wireTitleSourceValues.map[json["title_source"]],
        updatedAtMs: json["updated_at_ms"],
      );

  Map<String, dynamic> toJson() => {
    "action": wireConversationActionValues.reverse[action],
    "conversation_id": conversationId,
    "created_at_ms": createdAtMs,
    "latest_message_id": latestMessageId,
    "timestamp_ms": timestampMs,
    "title": title,
    "title_source": wireTitleSourceValues.reverse[titleSource],
    "updated_at_ms": updatedAtMs,
  };
}

enum WireConversationAction { CREATED, DELETED, UPDATED }

final wireConversationActionValues = EnumValues({
  "created": WireConversationAction.CREATED,
  "deleted": WireConversationAction.DELETED,
  "updated": WireConversationAction.UPDATED,
});

enum WireTitleSource { DERIVED, LLM, USER }

final wireTitleSourceValues = EnumValues({
  "derived": WireTitleSource.DERIVED,
  "llm": WireTitleSource.LLM,
  "user": WireTitleSource.USER,
});

class DeleteParams {
  final String conversationId;

  DeleteParams({required this.conversationId});

  factory DeleteParams.fromJson(Map<String, dynamic> json) =>
      DeleteParams(conversationId: json["conversation_id"]);

  Map<String, dynamic> toJson() => {"conversation_id": conversationId};
}

class DeleteResult {
  final String conversationId;
  final bool deleted;

  DeleteResult({required this.conversationId, required this.deleted});

  factory DeleteResult.fromJson(Map<String, dynamic> json) => DeleteResult(
    conversationId: json["conversation_id"],
    deleted: json["deleted"],
  );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "deleted": deleted,
  };
}

class DeltaEventParams {
  final String conversationId;
  final String delta;
  final bool reset;
  final int timestampMs;

  DeltaEventParams({
    required this.conversationId,
    required this.delta,
    required this.reset,
    required this.timestampMs,
  });

  factory DeltaEventParams.fromJson(Map<String, dynamic> json) =>
      DeltaEventParams(
        conversationId: json["conversation_id"],
        delta: json["delta"],
        reset: json["reset"],
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "delta": delta,
    "reset": reset,
    "timestamp_ms": timestampMs,
  };
}

class HelloParams {
  final int protocolVersion;

  HelloParams({required this.protocolVersion});

  factory HelloParams.fromJson(Map<String, dynamic> json) =>
      HelloParams(protocolVersion: json["protocol_version"]);

  Map<String, dynamic> toJson() => {"protocol_version": protocolVersion};
}

class HelloResult {
  final int maxProtocolVersion;
  final int minProtocolVersion;
  final String pluginVersion;
  final int protocolVersion;

  HelloResult({
    required this.maxProtocolVersion,
    required this.minProtocolVersion,
    required this.pluginVersion,
    required this.protocolVersion,
  });

  factory HelloResult.fromJson(Map<String, dynamic> json) => HelloResult(
    maxProtocolVersion: json["max_protocol_version"],
    minProtocolVersion: json["min_protocol_version"],
    pluginVersion: json["plugin_version"],
    protocolVersion: json["protocol_version"],
  );

  Map<String, dynamic> toJson() => {
    "max_protocol_version": maxProtocolVersion,
    "min_protocol_version": minProtocolVersion,
    "plugin_version": pluginVersion,
    "protocol_version": protocolVersion,
  };
}

class HistoryParams {
  final int? afterId;
  final int? beforeId;
  final String conversationId;
  final String? fingerprint;
  final int? limit;

  HistoryParams({
    required this.afterId,
    required this.beforeId,
    required this.conversationId,
    required this.fingerprint,
    required this.limit,
  });

  factory HistoryParams.fromJson(Map<String, dynamic> json) => HistoryParams(
    afterId: json["after_id"],
    beforeId: json["before_id"],
    conversationId: json["conversation_id"],
    fingerprint: json["fingerprint"],
    limit: json["limit"],
  );

  Map<String, dynamic> toJson() => {
    "after_id": afterId,
    "before_id": beforeId,
    "conversation_id": conversationId,
    "fingerprint": fingerprint,
    "limit": limit,
  };
}

class HistoryResult {
  final String conversationId;
  final String fingerprint;
  final bool hasMore;
  final List<HistoryMessageWire> messages;
  final bool unchanged;

  HistoryResult({
    required this.conversationId,
    required this.fingerprint,
    required this.hasMore,
    required this.messages,
    required this.unchanged,
  });

  factory HistoryResult.fromJson(Map<String, dynamic> json) => HistoryResult(
    conversationId: json["conversation_id"],
    fingerprint: json["fingerprint"],
    hasMore: json["has_more"],
    messages: List<HistoryMessageWire>.from(
      json["messages"].map((x) => HistoryMessageWire.fromJson(x)),
    ),
    unchanged: json["unchanged"],
  );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "fingerprint": fingerprint,
    "has_more": hasMore,
    "messages": List<dynamic>.from(messages.map((x) => x.toJson())),
    "unchanged": unchanged,
  };
}

class HistoryMessageWire {
  final String? clientMessageId;
  final String content;
  final int messageId;
  final WireMessageRole role;
  final List<ActivityStepWire> steps;
  final int timestampMs;

  HistoryMessageWire({
    required this.clientMessageId,
    required this.content,
    required this.messageId,
    required this.role,
    required this.steps,
    required this.timestampMs,
  });

  factory HistoryMessageWire.fromJson(Map<String, dynamic> json) =>
      HistoryMessageWire(
        clientMessageId: json["client_message_id"],
        content: json["content"],
        messageId: json["message_id"],
        role: wireMessageRoleValues.map[json["role"]]!,
        steps: List<ActivityStepWire>.from(
          json["steps"].map((x) => ActivityStepWire.fromJson(x)),
        ),
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "content": content,
    "message_id": messageId,
    "role": wireMessageRoleValues.reverse[role],
    "steps": List<dynamic>.from(steps.map((x) => x.toJson())),
    "timestamp_ms": timestampMs,
  };
}

enum WireMessageRole { ASSISTANT, USER }

final wireMessageRoleValues = EnumValues({
  "assistant": WireMessageRole.ASSISTANT,
  "user": WireMessageRole.USER,
});

class ActivityStepWire {
  final String? arguments;
  final int? durationMs;
  final String? error;
  final WireStepKind kind;
  final String? result;
  final WireStepStatus status;
  final String stepId;
  final String? text;
  final int timestampMs;
  final String? toolName;

  ActivityStepWire({
    required this.arguments,
    required this.durationMs,
    required this.error,
    required this.kind,
    required this.result,
    required this.status,
    required this.stepId,
    required this.text,
    required this.timestampMs,
    required this.toolName,
  });

  factory ActivityStepWire.fromJson(Map<String, dynamic> json) =>
      ActivityStepWire(
        arguments: json["arguments"],
        durationMs: json["duration_ms"],
        error: json["error"],
        kind: wireStepKindValues.map[json["kind"]]!,
        result: json["result"],
        status: wireStepStatusValues.map[json["status"]]!,
        stepId: json["step_id"],
        text: json["text"],
        timestampMs: json["timestamp_ms"],
        toolName: json["tool_name"],
      );

  Map<String, dynamic> toJson() => {
    "arguments": arguments,
    "duration_ms": durationMs,
    "error": error,
    "kind": wireStepKindValues.reverse[kind],
    "result": result,
    "status": wireStepStatusValues.reverse[status],
    "step_id": stepId,
    "text": text,
    "timestamp_ms": timestampMs,
    "tool_name": toolName,
  };
}

enum WireStepKind { THOUGHT, TOOL }

final wireStepKindValues = EnumValues({
  "thought": WireStepKind.THOUGHT,
  "tool": WireStepKind.TOOL,
});

enum WireStepStatus { COMPLETED, FAILED, RUNNING }

final wireStepStatusValues = EnumValues({
  "completed": WireStepStatus.COMPLETED,
  "failed": WireStepStatus.FAILED,
  "running": WireStepStatus.RUNNING,
});

class MessageEventParams {
  final String? clientMessageId;
  final String content;
  final String conversationId;
  final int? messageId;
  final WireMessageRole role;
  final int timestampMs;

  MessageEventParams({
    required this.clientMessageId,
    required this.content,
    required this.conversationId,
    required this.messageId,
    required this.role,
    required this.timestampMs,
  });

  factory MessageEventParams.fromJson(Map<String, dynamic> json) =>
      MessageEventParams(
        clientMessageId: json["client_message_id"],
        content: json["content"],
        conversationId: json["conversation_id"],
        messageId: json["message_id"],
        role: wireMessageRoleValues.map[json["role"]]!,
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "content": content,
    "conversation_id": conversationId,
    "message_id": messageId,
    "role": wireMessageRoleValues.reverse[role],
    "timestamp_ms": timestampMs,
  };
}

class PairParams {
  final String deviceName;

  PairParams({required this.deviceName});

  factory PairParams.fromJson(Map<String, dynamic> json) =>
      PairParams(deviceName: json["device_name"]);

  Map<String, dynamic> toJson() => {"device_name": deviceName};
}

class PairResult {
  final String deviceId;
  final String deviceSecret;
  final String previewKey;

  PairResult({
    required this.deviceId,
    required this.deviceSecret,
    required this.previewKey,
  });

  factory PairResult.fromJson(Map<String, dynamic> json) => PairResult(
    deviceId: json["device_id"],
    deviceSecret: json["device_secret"],
    previewKey: json["preview_key"],
  );

  Map<String, dynamic> toJson() => {
    "device_id": deviceId,
    "device_secret": deviceSecret,
    "preview_key": previewKey,
  };
}

class RenameParams {
  final String conversationId;
  final String title;

  RenameParams({required this.conversationId, required this.title});

  factory RenameParams.fromJson(Map<String, dynamic> json) => RenameParams(
    conversationId: json["conversation_id"],
    title: json["title"],
  );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "title": title,
  };
}

class RenameResult {
  final String conversationId;
  final String title;
  final WireTitleSource titleSource;

  RenameResult({
    required this.conversationId,
    required this.title,
    required this.titleSource,
  });

  factory RenameResult.fromJson(Map<String, dynamic> json) => RenameResult(
    conversationId: json["conversation_id"],
    title: json["title"],
    titleSource: wireTitleSourceValues.map[json["title_source"]]!,
  );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "title": title,
    "title_source": wireTitleSourceValues.reverse[titleSource],
  };
}

class RpcErrorData {
  final String details;
  final int? maxProtocolVersion;
  final int? minProtocolVersion;
  final String reason;

  RpcErrorData({
    required this.details,
    required this.maxProtocolVersion,
    required this.minProtocolVersion,
    required this.reason,
  });

  factory RpcErrorData.fromJson(Map<String, dynamic> json) => RpcErrorData(
    details: json["details"],
    maxProtocolVersion: json["max_protocol_version"],
    minProtocolVersion: json["min_protocol_version"],
    reason: json["reason"],
  );

  Map<String, dynamic> toJson() => {
    "details": details,
    "max_protocol_version": maxProtocolVersion,
    "min_protocol_version": minProtocolVersion,
    "reason": reason,
  };
}

class SendParams {
  final String clientMessageId;
  final String conversationId;
  final String text;

  SendParams({
    required this.clientMessageId,
    required this.conversationId,
    required this.text,
  });

  factory SendParams.fromJson(Map<String, dynamic> json) => SendParams(
    clientMessageId: json["client_message_id"],
    conversationId: json["conversation_id"],
    text: json["text"],
  );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
    "text": text,
  };
}

class SendResult {
  final String clientMessageId;
  final String conversationId;
  final bool deduplicated;

  SendResult({
    required this.clientMessageId,
    required this.conversationId,
    required this.deduplicated,
  });

  factory SendResult.fromJson(Map<String, dynamic> json) => SendResult(
    clientMessageId: json["client_message_id"],
    conversationId: json["conversation_id"],
    deduplicated: json["deduplicated"],
  );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
    "deduplicated": deduplicated,
  };
}

class StepEventParams {
  final String? arguments;
  final String conversationId;
  final int? durationMs;
  final String? error;
  final WireStepKind kind;
  final String? result;
  final WireStepStatus status;
  final String stepId;
  final String? text;
  final int timestampMs;
  final String? toolName;

  StepEventParams({
    required this.arguments,
    required this.conversationId,
    required this.durationMs,
    required this.error,
    required this.kind,
    required this.result,
    required this.status,
    required this.stepId,
    required this.text,
    required this.timestampMs,
    required this.toolName,
  });

  factory StepEventParams.fromJson(Map<String, dynamic> json) =>
      StepEventParams(
        arguments: json["arguments"],
        conversationId: json["conversation_id"],
        durationMs: json["duration_ms"],
        error: json["error"],
        kind: wireStepKindValues.map[json["kind"]]!,
        result: json["result"],
        status: wireStepStatusValues.map[json["status"]]!,
        stepId: json["step_id"],
        text: json["text"],
        timestampMs: json["timestamp_ms"],
        toolName: json["tool_name"],
      );

  Map<String, dynamic> toJson() => {
    "arguments": arguments,
    "conversation_id": conversationId,
    "duration_ms": durationMs,
    "error": error,
    "kind": wireStepKindValues.reverse[kind],
    "result": result,
    "status": wireStepStatusValues.reverse[status],
    "step_id": stepId,
    "text": text,
    "timestamp_ms": timestampMs,
    "tool_name": toolName,
  };
}

class StopParams {
  final String conversationId;

  StopParams({required this.conversationId});

  factory StopParams.fromJson(Map<String, dynamic> json) =>
      StopParams(conversationId: json["conversation_id"]);

  Map<String, dynamic> toJson() => {"conversation_id": conversationId};
}

class StopResult {
  final String conversationId;
  final bool stopped;

  StopResult({required this.conversationId, required this.stopped});

  factory StopResult.fromJson(Map<String, dynamic> json) => StopResult(
    conversationId: json["conversation_id"],
    stopped: json["stopped"],
  );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "stopped": stopped,
  };
}

class SyncResult {
  final List<ConversationSummaryWire> conversations;

  SyncResult({required this.conversations});

  factory SyncResult.fromJson(Map<String, dynamic> json) => SyncResult(
    conversations: List<ConversationSummaryWire>.from(
      json["conversations"].map((x) => ConversationSummaryWire.fromJson(x)),
    ),
  );

  Map<String, dynamic> toJson() => {
    "conversations": List<dynamic>.from(conversations.map((x) => x.toJson())),
  };
}

class ConversationSummaryWire {
  final String conversationId;
  final int createdAtMs;
  final int? latestMessageId;
  final String? title;
  final WireTitleSource? titleSource;
  final int updatedAtMs;

  ConversationSummaryWire({
    required this.conversationId,
    required this.createdAtMs,
    required this.latestMessageId,
    required this.title,
    required this.titleSource,
    required this.updatedAtMs,
  });

  factory ConversationSummaryWire.fromJson(Map<String, dynamic> json) =>
      ConversationSummaryWire(
        conversationId: json["conversation_id"],
        createdAtMs: json["created_at_ms"],
        latestMessageId: json["latest_message_id"],
        title: json["title"],
        titleSource: wireTitleSourceValues.map[json["title_source"]],
        updatedAtMs: json["updated_at_ms"],
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "created_at_ms": createdAtMs,
    "latest_message_id": latestMessageId,
    "title": title,
    "title_source": wireTitleSourceValues.reverse[titleSource],
    "updated_at_ms": updatedAtMs,
  };
}

class TurnEventParams {
  final String? clientMessageId;
  final String conversationId;
  final String? error;
  final WireTurnStatus status;
  final int timestampMs;

  TurnEventParams({
    required this.clientMessageId,
    required this.conversationId,
    required this.error,
    required this.status,
    required this.timestampMs,
  });

  factory TurnEventParams.fromJson(Map<String, dynamic> json) =>
      TurnEventParams(
        clientMessageId: json["client_message_id"],
        conversationId: json["conversation_id"],
        error: json["error"],
        status: wireTurnStatusValues.map[json["status"]]!,
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
    "error": error,
    "status": wireTurnStatusValues.reverse[status],
    "timestamp_ms": timestampMs,
  };
}

enum WireTurnStatus { FAILED, FINISHED, STARTED, STOPPED }

final wireTurnStatusValues = EnumValues({
  "failed": WireTurnStatus.FAILED,
  "finished": WireTurnStatus.FINISHED,
  "started": WireTurnStatus.STARTED,
  "stopped": WireTurnStatus.STOPPED,
});

class EnumValues<T> {
  Map<String, T> map;
  late Map<T, String> reverseMap;

  EnumValues(this.map);

  Map<T, String> get reverse {
    reverseMap = map.map((k, v) => MapEntry(v, k));
    return reverseMap;
  }
}
