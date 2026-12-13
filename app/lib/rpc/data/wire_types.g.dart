// To parse this JSON data, do
//
//     final apolloWireSchema = apolloWireSchemaFromJson(jsonString);

import 'dart:convert';

ApolloWireSchema apolloWireSchemaFromJson(String str) =>
    ApolloWireSchema.fromJson(json.decode(str));

String apolloWireSchemaToJson(ApolloWireSchema data) =>
    json.encode(data.toJson());

class ApolloWireSchema {
  final AckParams ackParams;
  final AckResult ackResult;
  final ActivityEventParams activityEventParams;
  final BeginPushParams beginPushParams;
  final BeginPushResult beginPushResult;
  final CancelQueuedParams cancelQueuedParams;
  final CancelQueuedResult cancelQueuedResult;
  final ClearPushParams clearPushParams;
  final Map<String, dynamic> clearPushResult;
  final Map<String, dynamic> commandsParams;
  final CommandsResult commandsResult;
  final ConfirmPushParams confirmPushParams;
  final Map<String, dynamic> confirmPushResult;
  final ConversationEventParams conversationEventParams;
  final ConversationReadEventParams conversationReadEventParams;
  final DeleteParams deleteParams;
  final DeleteResult deleteResult;
  final DeltaEventParams deltaEventParams;
  final GetAttachmentParams getAttachmentParams;
  final GetAttachmentResult getAttachmentResult;
  final HelloParams helloParams;
  final HelloResult helloResult;
  final HistoryParams historyParams;
  final HistoryResult historyResult;
  final InboxCardWire inboxEventParams;
  final MessageEventParams messageEventParams;
  final PairParams pairParams;
  final PairResult pairResult;
  final PendingMessageParams pendingMessageParams;
  final PromptClosedEventParams promptClosedEventParams;
  final PromptEventParams promptEventParams;
  final ReadConversationParams readConversationParams;
  final ReadConversationResult readConversationResult;
  final ReadInboxParams readInboxParams;
  final ReadInboxResult readInboxResult;
  final RenameParams renameParams;
  final RenameResult renameResult;
  final RespondParams respondParams;
  final RespondResult respondResult;
  final RpcErrorData rpcErrorData;
  final SendParams sendParams;
  final SendResult sendResult;
  final StepEventParams stepEventParams;
  final StopParams stopParams;
  final StopResult stopResult;
  final Map<String, dynamic> syncParams;
  final SyncResult syncResult;
  final TurnEventParams turnEventParams;
  final UploadChunkParams uploadChunkParams;
  final UploadChunkResult uploadChunkResult;
  final VisibilityParams visibilityParams;
  final Map<String, dynamic> visibilityResult;

  ApolloWireSchema({
    required this.ackParams,
    required this.ackResult,
    required this.activityEventParams,
    required this.beginPushParams,
    required this.beginPushResult,
    required this.cancelQueuedParams,
    required this.cancelQueuedResult,
    required this.clearPushParams,
    required this.clearPushResult,
    required this.commandsParams,
    required this.commandsResult,
    required this.confirmPushParams,
    required this.confirmPushResult,
    required this.conversationEventParams,
    required this.conversationReadEventParams,
    required this.deleteParams,
    required this.deleteResult,
    required this.deltaEventParams,
    required this.getAttachmentParams,
    required this.getAttachmentResult,
    required this.helloParams,
    required this.helloResult,
    required this.historyParams,
    required this.historyResult,
    required this.inboxEventParams,
    required this.messageEventParams,
    required this.pairParams,
    required this.pairResult,
    required this.pendingMessageParams,
    required this.promptClosedEventParams,
    required this.promptEventParams,
    required this.readConversationParams,
    required this.readConversationResult,
    required this.readInboxParams,
    required this.readInboxResult,
    required this.renameParams,
    required this.renameResult,
    required this.respondParams,
    required this.respondResult,
    required this.rpcErrorData,
    required this.sendParams,
    required this.sendResult,
    required this.stepEventParams,
    required this.stopParams,
    required this.stopResult,
    required this.syncParams,
    required this.syncResult,
    required this.turnEventParams,
    required this.uploadChunkParams,
    required this.uploadChunkResult,
    required this.visibilityParams,
    required this.visibilityResult,
  });

  factory ApolloWireSchema.fromJson(
    Map<String, dynamic> json,
  ) => ApolloWireSchema(
    ackParams: AckParams.fromJson(json["ack_params"]),
    ackResult: AckResult.fromJson(json["ack_result"]),
    activityEventParams: ActivityEventParams.fromJson(
      json["activity_event_params"],
    ),
    beginPushParams: BeginPushParams.fromJson(json["begin_push_params"]),
    beginPushResult: BeginPushResult.fromJson(json["begin_push_result"]),
    cancelQueuedParams: CancelQueuedParams.fromJson(
      json["cancel_queued_params"],
    ),
    cancelQueuedResult: CancelQueuedResult.fromJson(
      json["cancel_queued_result"],
    ),
    clearPushParams: ClearPushParams.fromJson(json["clear_push_params"]),
    clearPushResult: Map.from(json["clear_push_result"])
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
    commandsParams: Map.from(json["commands_params"])
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
    commandsResult: CommandsResult.fromJson(json["commands_result"]),
    confirmPushParams: ConfirmPushParams.fromJson(json["confirm_push_params"]),
    confirmPushResult: Map.from(json["confirm_push_result"])
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
    conversationEventParams: ConversationEventParams.fromJson(
      json["conversation_event_params"],
    ),
    conversationReadEventParams: ConversationReadEventParams.fromJson(
      json["conversation_read_event_params"],
    ),
    deleteParams: DeleteParams.fromJson(json["delete_params"]),
    deleteResult: DeleteResult.fromJson(json["delete_result"]),
    deltaEventParams: DeltaEventParams.fromJson(json["delta_event_params"]),
    getAttachmentParams: GetAttachmentParams.fromJson(
      json["get_attachment_params"],
    ),
    getAttachmentResult: GetAttachmentResult.fromJson(
      json["get_attachment_result"],
    ),
    helloParams: HelloParams.fromJson(json["hello_params"]),
    helloResult: HelloResult.fromJson(json["hello_result"]),
    historyParams: HistoryParams.fromJson(json["history_params"]),
    historyResult: HistoryResult.fromJson(json["history_result"]),
    inboxEventParams: InboxCardWire.fromJson(json["inbox_event_params"]),
    messageEventParams: MessageEventParams.fromJson(
      json["message_event_params"],
    ),
    pairParams: PairParams.fromJson(json["pair_params"]),
    pairResult: PairResult.fromJson(json["pair_result"]),
    pendingMessageParams: PendingMessageParams.fromJson(
      json["pending_message_params"],
    ),
    promptClosedEventParams: PromptClosedEventParams.fromJson(
      json["prompt_closed_event_params"],
    ),
    promptEventParams: PromptEventParams.fromJson(json["prompt_event_params"]),
    readConversationParams: ReadConversationParams.fromJson(
      json["read_conversation_params"],
    ),
    readConversationResult: ReadConversationResult.fromJson(
      json["read_conversation_result"],
    ),
    readInboxParams: ReadInboxParams.fromJson(json["read_inbox_params"]),
    readInboxResult: ReadInboxResult.fromJson(json["read_inbox_result"]),
    renameParams: RenameParams.fromJson(json["rename_params"]),
    renameResult: RenameResult.fromJson(json["rename_result"]),
    respondParams: RespondParams.fromJson(json["respond_params"]),
    respondResult: RespondResult.fromJson(json["respond_result"]),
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
    uploadChunkParams: UploadChunkParams.fromJson(json["upload_chunk_params"]),
    uploadChunkResult: UploadChunkResult.fromJson(json["upload_chunk_result"]),
    visibilityParams: VisibilityParams.fromJson(json["visibility_params"]),
    visibilityResult: Map.from(json["visibility_result"])
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
  );

  Map<String, dynamic> toJson() => {
    "ack_params": ackParams.toJson(),
    "ack_result": ackResult.toJson(),
    "activity_event_params": activityEventParams.toJson(),
    "begin_push_params": beginPushParams.toJson(),
    "begin_push_result": beginPushResult.toJson(),
    "cancel_queued_params": cancelQueuedParams.toJson(),
    "cancel_queued_result": cancelQueuedResult.toJson(),
    "clear_push_params": clearPushParams.toJson(),
    "clear_push_result": Map.from(clearPushResult)
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
    "commands_params": Map.from(commandsParams)
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
    "commands_result": commandsResult.toJson(),
    "confirm_push_params": confirmPushParams.toJson(),
    "confirm_push_result": Map.from(confirmPushResult)
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
    "conversation_event_params": conversationEventParams.toJson(),
    "conversation_read_event_params": conversationReadEventParams.toJson(),
    "delete_params": deleteParams.toJson(),
    "delete_result": deleteResult.toJson(),
    "delta_event_params": deltaEventParams.toJson(),
    "get_attachment_params": getAttachmentParams.toJson(),
    "get_attachment_result": getAttachmentResult.toJson(),
    "hello_params": helloParams.toJson(),
    "hello_result": helloResult.toJson(),
    "history_params": historyParams.toJson(),
    "history_result": historyResult.toJson(),
    "inbox_event_params": inboxEventParams.toJson(),
    "message_event_params": messageEventParams.toJson(),
    "pair_params": pairParams.toJson(),
    "pair_result": pairResult.toJson(),
    "pending_message_params": pendingMessageParams.toJson(),
    "prompt_closed_event_params": promptClosedEventParams.toJson(),
    "prompt_event_params": promptEventParams.toJson(),
    "read_conversation_params": readConversationParams.toJson(),
    "read_conversation_result": readConversationResult.toJson(),
    "read_inbox_params": readInboxParams.toJson(),
    "read_inbox_result": readInboxResult.toJson(),
    "rename_params": renameParams.toJson(),
    "rename_result": renameResult.toJson(),
    "respond_params": respondParams.toJson(),
    "respond_result": respondResult.toJson(),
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
    "upload_chunk_params": uploadChunkParams.toJson(),
    "upload_chunk_result": uploadChunkResult.toJson(),
    "visibility_params": visibilityParams.toJson(),
    "visibility_result": Map.from(visibilityResult)
        .map((k, v) => MapEntry<String, dynamic>(k, v)),
  };
}

class AckParams {
  final String eventId;

  AckParams({required this.eventId});

  factory AckParams.fromJson(Map<String, dynamic> json) =>
      AckParams(eventId: json["event_id"]);

  Map<String, dynamic> toJson() => {"event_id": eventId};
}

class AckResult {
  final bool ok;

  AckResult({required this.ok});

  factory AckResult.fromJson(Map<String, dynamic> json) =>
      AckResult(ok: json["ok"]);

  Map<String, dynamic> toJson() => {"ok": ok};
}

class ActivityEventParams {
  final List<StepEventParams> steps;

  ActivityEventParams({required this.steps});

  factory ActivityEventParams.fromJson(Map<String, dynamic> json) =>
      ActivityEventParams(
        steps: List<StepEventParams>.from(
          json["steps"].map((x) => StepEventParams.fromJson(x)),
        ),
      );

  Map<String, dynamic> toJson() => {
    "steps": List<dynamic>.from(steps.map((x) => x.toJson())),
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

class BeginPushParams {
  final String fid;
  final String requestId;

  BeginPushParams({required this.fid, required this.requestId});

  factory BeginPushParams.fromJson(Map<String, dynamic> json) =>
      BeginPushParams(fid: json["fid"], requestId: json["request_id"]);

  Map<String, dynamic> toJson() => {"fid": fid, "request_id": requestId};
}

class BeginPushResult {
  final bool authorized;

  BeginPushResult({required this.authorized});

  factory BeginPushResult.fromJson(Map<String, dynamic> json) =>
      BeginPushResult(authorized: json["authorized"]);

  Map<String, dynamic> toJson() => {"authorized": authorized};
}

class CancelQueuedParams {
  final String clientMessageId;
  final String conversationId;

  CancelQueuedParams({
    required this.clientMessageId,
    required this.conversationId,
  });

  factory CancelQueuedParams.fromJson(Map<String, dynamic> json) =>
      CancelQueuedParams(
        clientMessageId: json["client_message_id"],
        conversationId: json["conversation_id"],
      );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
  };
}

class CancelQueuedResult {
  final bool cancelled;

  CancelQueuedResult({required this.cancelled});

  factory CancelQueuedResult.fromJson(Map<String, dynamic> json) =>
      CancelQueuedResult(cancelled: json["cancelled"]);

  Map<String, dynamic> toJson() => {"cancelled": cancelled};
}

class ClearPushParams {
  ClearPushParams();

  factory ClearPushParams.fromJson(Map<String, dynamic> json) =>
      ClearPushParams();

  Map<String, dynamic> toJson() => {};
}

class CommandsResult {
  final List<SlashCommandWire> commands;

  CommandsResult({required this.commands});

  factory CommandsResult.fromJson(Map<String, dynamic> json) => CommandsResult(
    commands: List<SlashCommandWire>.from(
      json["commands"].map((x) => SlashCommandWire.fromJson(x)),
    ),
  );

  Map<String, dynamic> toJson() => {
    "commands": List<dynamic>.from(commands.map((x) => x.toJson())),
  };
}

class SlashCommandWire {
  final List<String> aliases;
  final String? argsHint;
  final String? category;
  final String description;
  final String name;
  final List<String> subcommands;

  SlashCommandWire({
    required this.aliases,
    required this.argsHint,
    required this.category,
    required this.description,
    required this.name,
    required this.subcommands,
  });

  factory SlashCommandWire.fromJson(Map<String, dynamic> json) =>
      SlashCommandWire(
        aliases: List<String>.from(json["aliases"].map((x) => x)),
        argsHint: json["args_hint"],
        category: json["category"],
        description: json["description"],
        name: json["name"],
        subcommands: List<String>.from(json["subcommands"].map((x) => x)),
      );

  Map<String, dynamic> toJson() => {
    "aliases": List<dynamic>.from(aliases.map((x) => x)),
    "args_hint": argsHint,
    "category": category,
    "description": description,
    "name": name,
    "subcommands": List<dynamic>.from(subcommands.map((x) => x)),
  };
}

class ConfirmPushParams {
  final String challenge;
  final String fid;
  final String requestId;

  ConfirmPushParams({
    required this.challenge,
    required this.fid,
    required this.requestId,
  });

  factory ConfirmPushParams.fromJson(Map<String, dynamic> json) =>
      ConfirmPushParams(
        challenge: json["challenge"],
        fid: json["fid"],
        requestId: json["request_id"],
      );

  Map<String, dynamic> toJson() => {
    "challenge": challenge,
    "fid": fid,
    "request_id": requestId,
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

class ConversationReadEventParams {
  final String conversationId;
  final int throughId;

  ConversationReadEventParams({
    required this.conversationId,
    required this.throughId,
  });

  factory ConversationReadEventParams.fromJson(Map<String, dynamic> json) =>
      ConversationReadEventParams(
        conversationId: json["conversation_id"],
        throughId: json["through_id"],
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "through_id": throughId,
  };
}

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

class GetAttachmentParams {
  final String id;
  final int offset;

  GetAttachmentParams({required this.id, required this.offset});

  factory GetAttachmentParams.fromJson(Map<String, dynamic> json) =>
      GetAttachmentParams(id: json["id"], offset: json["offset"]);

  Map<String, dynamic> toJson() => {"id": id, "offset": offset};
}

class GetAttachmentResult {
  final String dataBase64;

  GetAttachmentResult({required this.dataBase64});

  factory GetAttachmentResult.fromJson(Map<String, dynamic> json) =>
      GetAttachmentResult(dataBase64: json["data_base64"]);

  Map<String, dynamic> toJson() => {"data_base64": dataBase64};
}

class HelloParams {
  final int protocolVersion;
  final bool sessionVisibility;

  HelloParams({required this.protocolVersion, required this.sessionVisibility});

  factory HelloParams.fromJson(Map<String, dynamic> json) => HelloParams(
    protocolVersion: json["protocol_version"],
    sessionVisibility: json["session_visibility"],
  );

  Map<String, dynamic> toJson() => {
    "protocol_version": protocolVersion,
    "session_visibility": sessionVisibility,
  };
}

class HelloResult {
  final int maxProtocolVersion;
  final int minProtocolVersion;
  final String pluginVersion;
  final int protocolVersion;
  final bool? sessionVisibility;

  HelloResult({
    required this.maxProtocolVersion,
    required this.minProtocolVersion,
    required this.pluginVersion,
    required this.protocolVersion,
    this.sessionVisibility,
  });

  factory HelloResult.fromJson(Map<String, dynamic> json) => HelloResult(
    maxProtocolVersion: json["max_protocol_version"],
    minProtocolVersion: json["min_protocol_version"],
    pluginVersion: json["plugin_version"],
    protocolVersion: json["protocol_version"],
    sessionVisibility: json["session_visibility"],
  );

  Map<String, dynamic> toJson() => {
    "max_protocol_version": maxProtocolVersion,
    "min_protocol_version": minProtocolVersion,
    "plugin_version": pluginVersion,
    "protocol_version": protocolVersion,
    "session_visibility": sessionVisibility,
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
  final List<AttachmentWire>? attachments;
  final String? clientMessageId;
  final String content;
  final List<String>? mergedClientMessageIds;
  final int messageId;
  final WireMessageRole role;
  final List<int>? steeringLines;
  final List<ActivityStepWire> steps;
  final int timestampMs;

  HistoryMessageWire({
    this.attachments,
    required this.clientMessageId,
    required this.content,
    this.mergedClientMessageIds,
    required this.messageId,
    required this.role,
    this.steeringLines,
    required this.steps,
    required this.timestampMs,
  });

  factory HistoryMessageWire.fromJson(Map<String, dynamic> json) =>
      HistoryMessageWire(
        attachments: json["attachments"] == null
            ? []
            : List<AttachmentWire>.from(
                json["attachments"]!.map((x) => AttachmentWire.fromJson(x)),
              ),
        clientMessageId: json["client_message_id"],
        content: json["content"],
        mergedClientMessageIds: json["merged_client_message_ids"] == null
            ? []
            : List<String>.from(
                json["merged_client_message_ids"]!.map((x) => x),
              ),
        messageId: json["message_id"],
        role: wireMessageRoleValues.map[json["role"]]!,
        steeringLines: json["steering_lines"] == null
            ? []
            : List<int>.from(json["steering_lines"]!.map((x) => x)),
        steps: List<ActivityStepWire>.from(
          json["steps"].map((x) => ActivityStepWire.fromJson(x)),
        ),
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "attachments": attachments == null
        ? []
        : List<dynamic>.from(attachments!.map((x) => x.toJson())),
    "client_message_id": clientMessageId,
    "content": content,
    "merged_client_message_ids": mergedClientMessageIds == null
        ? []
        : List<dynamic>.from(mergedClientMessageIds!.map((x) => x)),
    "message_id": messageId,
    "role": wireMessageRoleValues.reverse[role],
    "steering_lines": steeringLines == null
        ? []
        : List<dynamic>.from(steeringLines!.map((x) => x)),
    "steps": List<dynamic>.from(steps.map((x) => x.toJson())),
    "timestamp_ms": timestampMs,
  };
}

class AttachmentWire {
  final String id;
  final bool? inlineImage;
  final String mimeType;
  final String name;
  final int sizeBytes;

  AttachmentWire({
    required this.id,
    this.inlineImage,
    required this.mimeType,
    required this.name,
    required this.sizeBytes,
  });

  factory AttachmentWire.fromJson(Map<String, dynamic> json) => AttachmentWire(
    id: json["id"],
    inlineImage: json["inline_image"],
    mimeType: json["mime_type"],
    name: json["name"],
    sizeBytes: json["size_bytes"],
  );

  Map<String, dynamic> toJson() => {
    "id": id,
    "inline_image": inlineImage,
    "mime_type": mimeType,
    "name": name,
    "size_bytes": sizeBytes,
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

class InboxCardWire {
  final int cardId;
  final String content;
  final String? conversationId;
  final int createdAtMs;
  final String? eventId;
  final bool isRead;
  final String? title;

  InboxCardWire({
    required this.cardId,
    required this.content,
    required this.conversationId,
    required this.createdAtMs,
    this.eventId,
    required this.isRead,
    required this.title,
  });

  factory InboxCardWire.fromJson(Map<String, dynamic> json) => InboxCardWire(
    cardId: json["card_id"],
    content: json["content"],
    conversationId: json["conversation_id"],
    createdAtMs: json["created_at_ms"],
    eventId: json["event_id"],
    isRead: json["is_read"],
    title: json["title"],
  );

  Map<String, dynamic> toJson() => {
    "card_id": cardId,
    "content": content,
    "conversation_id": conversationId,
    "created_at_ms": createdAtMs,
    "event_id": eventId,
    "is_read": isRead,
    "title": title,
  };
}

class MessageEventParams {
  final CompletedActivityWire? activity;
  final List<AttachmentWire>? attachments;
  final String? clientMessageId;
  final String content;
  final String conversationId;
  final String? eventId;
  final List<String>? mergedClientMessageIds;
  final int? messageId;
  final WireMessageRole role;
  final List<int>? steeringLines;
  final int timestampMs;

  MessageEventParams({
    this.activity,
    this.attachments,
    required this.clientMessageId,
    required this.content,
    required this.conversationId,
    this.eventId,
    this.mergedClientMessageIds,
    required this.messageId,
    required this.role,
    this.steeringLines,
    required this.timestampMs,
  });

  factory MessageEventParams.fromJson(Map<String, dynamic> json) =>
      MessageEventParams(
        activity: json["activity"] == null
            ? null
            : CompletedActivityWire.fromJson(json["activity"]),
        attachments: json["attachments"] == null
            ? []
            : List<AttachmentWire>.from(
                json["attachments"]!.map((x) => AttachmentWire.fromJson(x)),
              ),
        clientMessageId: json["client_message_id"],
        content: json["content"],
        conversationId: json["conversation_id"],
        eventId: json["event_id"],
        mergedClientMessageIds: json["merged_client_message_ids"] == null
            ? []
            : List<String>.from(
                json["merged_client_message_ids"]!.map((x) => x),
              ),
        messageId: json["message_id"],
        role: wireMessageRoleValues.map[json["role"]]!,
        steeringLines: json["steering_lines"] == null
            ? []
            : List<int>.from(json["steering_lines"]!.map((x) => x)),
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "activity": activity?.toJson(),
    "attachments": attachments == null
        ? []
        : List<dynamic>.from(attachments!.map((x) => x.toJson())),
    "client_message_id": clientMessageId,
    "content": content,
    "conversation_id": conversationId,
    "event_id": eventId,
    "merged_client_message_ids": mergedClientMessageIds == null
        ? []
        : List<dynamic>.from(mergedClientMessageIds!.map((x) => x)),
    "message_id": messageId,
    "role": wireMessageRoleValues.reverse[role],
    "steering_lines": steeringLines == null
        ? []
        : List<dynamic>.from(steeringLines!.map((x) => x)),
    "timestamp_ms": timestampMs,
  };
}

class CompletedActivityWire {
  final List<ActivityStepWire> steps;

  CompletedActivityWire({required this.steps});

  factory CompletedActivityWire.fromJson(Map<String, dynamic> json) =>
      CompletedActivityWire(
        steps: List<ActivityStepWire>.from(
          json["steps"].map((x) => ActivityStepWire.fromJson(x)),
        ),
      );

  Map<String, dynamic> toJson() => {
    "steps": List<dynamic>.from(steps.map((x) => x.toJson())),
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

class PendingMessageParams {
  final List<AttachmentWire> attachments;
  final String clientMessageId;
  final String conversationId;
  final bool isQueued;
  final bool removed;
  final String text;

  PendingMessageParams({
    required this.attachments,
    required this.clientMessageId,
    required this.conversationId,
    required this.isQueued,
    required this.removed,
    required this.text,
  });

  factory PendingMessageParams.fromJson(Map<String, dynamic> json) =>
      PendingMessageParams(
        attachments: List<AttachmentWire>.from(
          json["attachments"].map((x) => AttachmentWire.fromJson(x)),
        ),
        clientMessageId: json["client_message_id"],
        conversationId: json["conversation_id"],
        isQueued: json["is_queued"],
        removed: json["removed"],
        text: json["text"],
      );

  Map<String, dynamic> toJson() => {
    "attachments": List<dynamic>.from(attachments.map((x) => x.toJson())),
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
    "is_queued": isQueued,
    "removed": removed,
    "text": text,
  };
}

class PromptClosedEventParams {
  final String conversationId;
  final WirePromptKind kind;
  final String promptId;
  final WirePromptCloseReason reason;
  final int timestampMs;

  PromptClosedEventParams({
    required this.conversationId,
    required this.kind,
    required this.promptId,
    required this.reason,
    required this.timestampMs,
  });

  factory PromptClosedEventParams.fromJson(Map<String, dynamic> json) =>
      PromptClosedEventParams(
        conversationId: json["conversation_id"],
        kind: wirePromptKindValues.map[json["kind"]]!,
        promptId: json["prompt_id"],
        reason: wirePromptCloseReasonValues.map[json["reason"]]!,
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "kind": wirePromptKindValues.reverse[kind],
    "prompt_id": promptId,
    "reason": wirePromptCloseReasonValues.reverse[reason],
    "timestamp_ms": timestampMs,
  };
}

enum WirePromptKind {
  APPROVAL,
  CHOICE_PICKER,
  MODEL_PICKER,
  QUESTION,
  SLASH_CONFIRM,
}

final wirePromptKindValues = EnumValues({
  "approval": WirePromptKind.APPROVAL,
  "choice_picker": WirePromptKind.CHOICE_PICKER,
  "model_picker": WirePromptKind.MODEL_PICKER,
  "question": WirePromptKind.QUESTION,
  "slash_confirm": WirePromptKind.SLASH_CONFIRM,
});

enum WirePromptCloseReason { ANSWERED, CANCELLED, SKIPPED, TIMED_OUT }

final wirePromptCloseReasonValues = EnumValues({
  "answered": WirePromptCloseReason.ANSWERED,
  "cancelled": WirePromptCloseReason.CANCELLED,
  "skipped": WirePromptCloseReason.SKIPPED,
  "timed_out": WirePromptCloseReason.TIMED_OUT,
});

class PromptEventParams {
  final ApprovalPromptWire? approval;
  final ChoicePickerPromptWire? choicePicker;
  final String conversationId;
  final String? eventId;
  final WirePromptKind kind;
  final ModelPickerPromptWire? modelPicker;
  final String promptId;
  final QuestionPromptWire? question;
  final SlashConfirmPromptWire? slashConfirm;
  final int timestampMs;

  PromptEventParams({
    required this.approval,
    required this.choicePicker,
    required this.conversationId,
    this.eventId,
    required this.kind,
    required this.modelPicker,
    required this.promptId,
    required this.question,
    required this.slashConfirm,
    required this.timestampMs,
  });

  factory PromptEventParams.fromJson(Map<String, dynamic> json) =>
      PromptEventParams(
        approval: json["approval"] == null
            ? null
            : ApprovalPromptWire.fromJson(json["approval"]),
        choicePicker: json["choice_picker"] == null
            ? null
            : ChoicePickerPromptWire.fromJson(json["choice_picker"]),
        conversationId: json["conversation_id"],
        eventId: json["event_id"],
        kind: wirePromptKindValues.map[json["kind"]]!,
        modelPicker: json["model_picker"] == null
            ? null
            : ModelPickerPromptWire.fromJson(json["model_picker"]),
        promptId: json["prompt_id"],
        question: json["question"] == null
            ? null
            : QuestionPromptWire.fromJson(json["question"]),
        slashConfirm: json["slash_confirm"] == null
            ? null
            : SlashConfirmPromptWire.fromJson(json["slash_confirm"]),
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "approval": approval?.toJson(),
    "choice_picker": choicePicker?.toJson(),
    "conversation_id": conversationId,
    "event_id": eventId,
    "kind": wirePromptKindValues.reverse[kind],
    "model_picker": modelPicker?.toJson(),
    "prompt_id": promptId,
    "question": question?.toJson(),
    "slash_confirm": slashConfirm?.toJson(),
    "timestamp_ms": timestampMs,
  };
}

class ApprovalPromptWire {
  final List<ApprovalActionWire> actions;
  final String command;
  final String? reason;
  final bool smartDenied;
  final int? timeoutSeconds;

  ApprovalPromptWire({
    required this.actions,
    required this.command,
    required this.reason,
    required this.smartDenied,
    required this.timeoutSeconds,
  });

  factory ApprovalPromptWire.fromJson(Map<String, dynamic> json) =>
      ApprovalPromptWire(
        actions: List<ApprovalActionWire>.from(
          json["actions"].map((x) => ApprovalActionWire.fromJson(x)),
        ),
        command: json["command"],
        reason: json["reason"],
        smartDenied: json["smart_denied"],
        timeoutSeconds: json["timeout_seconds"],
      );

  Map<String, dynamic> toJson() => {
    "actions": List<dynamic>.from(actions.map((x) => x.toJson())),
    "command": command,
    "reason": reason,
    "smart_denied": smartDenied,
    "timeout_seconds": timeoutSeconds,
  };
}

class ApprovalActionWire {
  final String choice;
  final String label;
  final WirePromptActionStyle style;

  ApprovalActionWire({
    required this.choice,
    required this.label,
    required this.style,
  });

  factory ApprovalActionWire.fromJson(Map<String, dynamic> json) =>
      ApprovalActionWire(
        choice: json["choice"],
        label: json["label"],
        style: wirePromptActionStyleValues.map[json["style"]]!,
      );

  Map<String, dynamic> toJson() => {
    "choice": choice,
    "label": label,
    "style": wirePromptActionStyleValues.reverse[style],
  };
}

enum WirePromptActionStyle { DANGER, PRIMARY, SECONDARY }

final wirePromptActionStyleValues = EnumValues({
  "danger": WirePromptActionStyle.DANGER,
  "primary": WirePromptActionStyle.PRIMARY,
  "secondary": WirePromptActionStyle.SECONDARY,
});

class ChoicePickerPromptWire {
  final bool allowCancel;
  final List<ChoicePickerOptionWire> choices;
  final bool isOffer;
  final String? subtitle;
  final int? timeoutSeconds;
  final String title;

  ChoicePickerPromptWire({
    required this.allowCancel,
    required this.choices,
    required this.isOffer,
    required this.subtitle,
    required this.timeoutSeconds,
    required this.title,
  });

  factory ChoicePickerPromptWire.fromJson(Map<String, dynamic> json) =>
      ChoicePickerPromptWire(
        allowCancel: json["allow_cancel"],
        choices: List<ChoicePickerOptionWire>.from(
          json["choices"].map((x) => ChoicePickerOptionWire.fromJson(x)),
        ),
        isOffer: json["is_offer"],
        subtitle: json["subtitle"],
        timeoutSeconds: json["timeout_seconds"],
        title: json["title"],
      );

  Map<String, dynamic> toJson() => {
    "allow_cancel": allowCancel,
    "choices": List<dynamic>.from(choices.map((x) => x.toJson())),
    "is_offer": isOffer,
    "subtitle": subtitle,
    "timeout_seconds": timeoutSeconds,
    "title": title,
  };
}

class ChoicePickerOptionWire {
  final bool isCurrent;
  final String label;
  final String value;

  ChoicePickerOptionWire({
    required this.isCurrent,
    required this.label,
    required this.value,
  });

  factory ChoicePickerOptionWire.fromJson(Map<String, dynamic> json) =>
      ChoicePickerOptionWire(
        isCurrent: json["is_current"],
        label: json["label"],
        value: json["value"],
      );

  Map<String, dynamic> toJson() => {
    "is_current": isCurrent,
    "label": label,
    "value": value,
  };
}

class ModelPickerPromptWire {
  final String? currentModel;
  final String? currentProvider;
  final String? currentProviderName;
  final List<ModelPickerProviderWire> providers;
  final int? timeoutSeconds;

  ModelPickerPromptWire({
    required this.currentModel,
    required this.currentProvider,
    required this.currentProviderName,
    required this.providers,
    required this.timeoutSeconds,
  });

  factory ModelPickerPromptWire.fromJson(Map<String, dynamic> json) =>
      ModelPickerPromptWire(
        currentModel: json["current_model"],
        currentProvider: json["current_provider"],
        currentProviderName: json["current_provider_name"],
        providers: List<ModelPickerProviderWire>.from(
          json["providers"].map((x) => ModelPickerProviderWire.fromJson(x)),
        ),
        timeoutSeconds: json["timeout_seconds"],
      );

  Map<String, dynamic> toJson() => {
    "current_model": currentModel,
    "current_provider": currentProvider,
    "current_provider_name": currentProviderName,
    "providers": List<dynamic>.from(providers.map((x) => x.toJson())),
    "timeout_seconds": timeoutSeconds,
  };
}

class ModelPickerProviderWire {
  final bool isCurrent;
  final List<ModelPickerModelWire> models;
  final String name;
  final String? planLine;
  final String slug;
  final int totalModels;

  ModelPickerProviderWire({
    required this.isCurrent,
    required this.models,
    required this.name,
    required this.planLine,
    required this.slug,
    required this.totalModels,
  });

  factory ModelPickerProviderWire.fromJson(Map<String, dynamic> json) =>
      ModelPickerProviderWire(
        isCurrent: json["is_current"],
        models: List<ModelPickerModelWire>.from(
          json["models"].map((x) => ModelPickerModelWire.fromJson(x)),
        ),
        name: json["name"],
        planLine: json["plan_line"],
        slug: json["slug"],
        totalModels: json["total_models"],
      );

  Map<String, dynamic> toJson() => {
    "is_current": isCurrent,
    "models": List<dynamic>.from(models.map((x) => x.toJson())),
    "name": name,
    "plan_line": planLine,
    "slug": slug,
    "total_models": totalModels,
  };
}

class ModelPickerModelWire {
  final bool isCurrent;
  final String label;
  final String modelId;
  final String? usageBadge;

  ModelPickerModelWire({
    required this.isCurrent,
    required this.label,
    required this.modelId,
    required this.usageBadge,
  });

  factory ModelPickerModelWire.fromJson(Map<String, dynamic> json) =>
      ModelPickerModelWire(
        isCurrent: json["is_current"],
        label: json["label"],
        modelId: json["model_id"],
        usageBadge: json["usage_badge"],
      );

  Map<String, dynamic> toJson() => {
    "is_current": isCurrent,
    "label": label,
    "model_id": modelId,
    "usage_badge": usageBadge,
  };
}

class QuestionPromptWire {
  final bool allowFreeText;
  final bool allowSkip;
  final List<PromptChoiceWire> choices;
  final bool multiSelect;
  final String question;

  QuestionPromptWire({
    required this.allowFreeText,
    required this.allowSkip,
    required this.choices,
    required this.multiSelect,
    required this.question,
  });

  factory QuestionPromptWire.fromJson(Map<String, dynamic> json) =>
      QuestionPromptWire(
        allowFreeText: json["allow_free_text"],
        allowSkip: json["allow_skip"],
        choices: List<PromptChoiceWire>.from(
          json["choices"].map((x) => PromptChoiceWire.fromJson(x)),
        ),
        multiSelect: json["multi_select"],
        question: json["question"],
      );

  Map<String, dynamic> toJson() => {
    "allow_free_text": allowFreeText,
    "allow_skip": allowSkip,
    "choices": List<dynamic>.from(choices.map((x) => x.toJson())),
    "multi_select": multiSelect,
    "question": question,
  };
}

class PromptChoiceWire {
  final String label;
  final bool recommended;

  PromptChoiceWire({required this.label, required this.recommended});

  factory PromptChoiceWire.fromJson(Map<String, dynamic> json) =>
      PromptChoiceWire(label: json["label"], recommended: json["recommended"]);

  Map<String, dynamic> toJson() => {"label": label, "recommended": recommended};
}

class SlashConfirmPromptWire {
  final List<SlashConfirmActionWire> actions;
  final String message;
  final int? timeoutSeconds;
  final String title;

  SlashConfirmPromptWire({
    required this.actions,
    required this.message,
    required this.timeoutSeconds,
    required this.title,
  });

  factory SlashConfirmPromptWire.fromJson(Map<String, dynamic> json) =>
      SlashConfirmPromptWire(
        actions: List<SlashConfirmActionWire>.from(
          json["actions"].map((x) => SlashConfirmActionWire.fromJson(x)),
        ),
        message: json["message"],
        timeoutSeconds: json["timeout_seconds"],
        title: json["title"],
      );

  Map<String, dynamic> toJson() => {
    "actions": List<dynamic>.from(actions.map((x) => x.toJson())),
    "message": message,
    "timeout_seconds": timeoutSeconds,
    "title": title,
  };
}

class SlashConfirmActionWire {
  final String choice;
  final String label;
  final WirePromptActionStyle style;

  SlashConfirmActionWire({
    required this.choice,
    required this.label,
    required this.style,
  });

  factory SlashConfirmActionWire.fromJson(Map<String, dynamic> json) =>
      SlashConfirmActionWire(
        choice: json["choice"],
        label: json["label"],
        style: wirePromptActionStyleValues.map[json["style"]]!,
      );

  Map<String, dynamic> toJson() => {
    "choice": choice,
    "label": label,
    "style": wirePromptActionStyleValues.reverse[style],
  };
}

class ReadConversationParams {
  final String conversationId;
  final int throughId;

  ReadConversationParams({
    required this.conversationId,
    required this.throughId,
  });

  factory ReadConversationParams.fromJson(Map<String, dynamic> json) =>
      ReadConversationParams(
        conversationId: json["conversation_id"],
        throughId: json["through_id"],
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "through_id": throughId,
  };
}

class ReadConversationResult {
  final String conversationId;
  final int throughId;

  ReadConversationResult({
    required this.conversationId,
    required this.throughId,
  });

  factory ReadConversationResult.fromJson(Map<String, dynamic> json) =>
      ReadConversationResult(
        conversationId: json["conversation_id"],
        throughId: json["through_id"],
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "through_id": throughId,
  };
}

class ReadInboxParams {
  final int throughId;

  ReadInboxParams({required this.throughId});

  factory ReadInboxParams.fromJson(Map<String, dynamic> json) =>
      ReadInboxParams(throughId: json["through_id"]);

  Map<String, dynamic> toJson() => {"through_id": throughId};
}

class ReadInboxResult {
  final int throughId;

  ReadInboxResult({required this.throughId});

  factory ReadInboxResult.fromJson(Map<String, dynamic> json) =>
      ReadInboxResult(throughId: json["through_id"]);

  Map<String, dynamic> toJson() => {"through_id": throughId};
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

class RespondParams {
  final bool cancel;
  final String? choice;
  final List<String>? choices;
  final String conversationId;
  final String promptId;
  final String? provider;
  final bool skip;
  final String? text;

  RespondParams({
    required this.cancel,
    required this.choice,
    required this.choices,
    required this.conversationId,
    required this.promptId,
    required this.provider,
    required this.skip,
    required this.text,
  });

  factory RespondParams.fromJson(Map<String, dynamic> json) => RespondParams(
    cancel: json["cancel"],
    choice: json["choice"],
    choices: json["choices"] == null
        ? []
        : List<String>.from(json["choices"]!.map((x) => x)),
    conversationId: json["conversation_id"],
    promptId: json["prompt_id"],
    provider: json["provider"],
    skip: json["skip"],
    text: json["text"],
  );

  Map<String, dynamic> toJson() => {
    "cancel": cancel,
    "choice": choice,
    "choices": choices == null
        ? []
        : List<dynamic>.from(choices!.map((x) => x)),
    "conversation_id": conversationId,
    "prompt_id": promptId,
    "provider": provider,
    "skip": skip,
    "text": text,
  };
}

class RespondResult {
  final bool accepted;
  final String conversationId;
  final String promptId;
  final WirePromptCloseReason reason;

  RespondResult({
    required this.accepted,
    required this.conversationId,
    required this.promptId,
    required this.reason,
  });

  factory RespondResult.fromJson(Map<String, dynamic> json) => RespondResult(
    accepted: json["accepted"],
    conversationId: json["conversation_id"],
    promptId: json["prompt_id"],
    reason: wirePromptCloseReasonValues.map[json["reason"]]!,
  );

  Map<String, dynamic> toJson() => {
    "accepted": accepted,
    "conversation_id": conversationId,
    "prompt_id": promptId,
    "reason": wirePromptCloseReasonValues.reverse[reason],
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
  final List<UploadWire>? attachments;
  final String clientMessageId;
  final String conversationId;
  final int? inboxCardId;
  final String text;

  SendParams({
    this.attachments,
    required this.clientMessageId,
    required this.conversationId,
    required this.inboxCardId,
    required this.text,
  });

  factory SendParams.fromJson(Map<String, dynamic> json) => SendParams(
    attachments: json["attachments"] == null
        ? []
        : List<UploadWire>.from(
            json["attachments"]!.map((x) => UploadWire.fromJson(x)),
          ),
    clientMessageId: json["client_message_id"],
    conversationId: json["conversation_id"],
    inboxCardId: json["inbox_card_id"],
    text: json["text"],
  );

  Map<String, dynamic> toJson() => {
    "attachments": attachments == null
        ? []
        : List<dynamic>.from(attachments!.map((x) => x.toJson())),
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
    "inbox_card_id": inboxCardId,
    "text": text,
  };
}

class UploadWire {
  final String? dataBase64;
  final bool inlineImage;
  final String mimeType;
  final String name;
  final int? sizeBytes;

  UploadWire({
    this.dataBase64,
    required this.inlineImage,
    required this.mimeType,
    required this.name,
    this.sizeBytes,
  });

  factory UploadWire.fromJson(Map<String, dynamic> json) => UploadWire(
    dataBase64: json["data_base64"],
    inlineImage: json["inline_image"],
    mimeType: json["mime_type"],
    name: json["name"],
    sizeBytes: json["size_bytes"],
  );

  Map<String, dynamic> toJson() => {
    "data_base64": dataBase64,
    "inline_image": inlineImage,
    "mime_type": mimeType,
    "name": name,
    "size_bytes": sizeBytes,
  };
}

class SendResult {
  final List<AttachmentWire>? attachments;
  final String clientMessageId;
  final String conversationId;
  final bool deduplicated;
  final bool? pending;

  SendResult({
    this.attachments,
    required this.clientMessageId,
    required this.conversationId,
    required this.deduplicated,
    this.pending,
  });

  factory SendResult.fromJson(Map<String, dynamic> json) => SendResult(
    attachments: json["attachments"] == null
        ? []
        : List<AttachmentWire>.from(
            json["attachments"]!.map((x) => AttachmentWire.fromJson(x)),
          ),
    clientMessageId: json["client_message_id"],
    conversationId: json["conversation_id"],
    deduplicated: json["deduplicated"],
    pending: json["pending"],
  );

  Map<String, dynamic> toJson() => {
    "attachments": attachments == null
        ? []
        : List<dynamic>.from(attachments!.map((x) => x.toJson())),
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
    "deduplicated": deduplicated,
    "pending": pending,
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
  final List<InboxCardWire> inbox;
  final List<PromptEventParams> prompts;

  SyncResult({
    required this.conversations,
    required this.inbox,
    required this.prompts,
  });

  factory SyncResult.fromJson(Map<String, dynamic> json) => SyncResult(
    conversations: List<ConversationSummaryWire>.from(
      json["conversations"].map((x) => ConversationSummaryWire.fromJson(x)),
    ),
    inbox: List<InboxCardWire>.from(
      json["inbox"].map((x) => InboxCardWire.fromJson(x)),
    ),
    prompts: List<PromptEventParams>.from(
      json["prompts"].map((x) => PromptEventParams.fromJson(x)),
    ),
  );

  Map<String, dynamic> toJson() => {
    "conversations": List<dynamic>.from(conversations.map((x) => x.toJson())),
    "inbox": List<dynamic>.from(inbox.map((x) => x.toJson())),
    "prompts": List<dynamic>.from(prompts.map((x) => x.toJson())),
  };
}

class ConversationSummaryWire {
  final String conversationId;
  final int createdAtMs;
  final int? lastReadMessageId;
  final int? latestMessageId;
  final String? latestMessagePreview;
  final String? title;
  final WireTitleSource? titleSource;
  final int updatedAtMs;

  ConversationSummaryWire({
    required this.conversationId,
    required this.createdAtMs,
    this.lastReadMessageId,
    required this.latestMessageId,
    required this.latestMessagePreview,
    required this.title,
    required this.titleSource,
    required this.updatedAtMs,
  });

  factory ConversationSummaryWire.fromJson(Map<String, dynamic> json) =>
      ConversationSummaryWire(
        conversationId: json["conversation_id"],
        createdAtMs: json["created_at_ms"],
        lastReadMessageId: json["last_read_message_id"],
        latestMessageId: json["latest_message_id"],
        latestMessagePreview: json["latest_message_preview"],
        title: json["title"],
        titleSource: wireTitleSourceValues.map[json["title_source"]],
        updatedAtMs: json["updated_at_ms"],
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "created_at_ms": createdAtMs,
    "last_read_message_id": lastReadMessageId,
    "latest_message_id": latestMessageId,
    "latest_message_preview": latestMessagePreview,
    "title": title,
    "title_source": wireTitleSourceValues.reverse[titleSource],
    "updated_at_ms": updatedAtMs,
  };
}

class TurnEventParams {
  final String? clientMessageId;
  final String conversationId;
  final String? error;
  final String? eventId;
  final WireTurnStatus status;
  final int timestampMs;

  TurnEventParams({
    required this.clientMessageId,
    required this.conversationId,
    required this.error,
    this.eventId,
    required this.status,
    required this.timestampMs,
  });

  factory TurnEventParams.fromJson(Map<String, dynamic> json) =>
      TurnEventParams(
        clientMessageId: json["client_message_id"],
        conversationId: json["conversation_id"],
        error: json["error"],
        eventId: json["event_id"],
        status: wireTurnStatusValues.map[json["status"]]!,
        timestampMs: json["timestamp_ms"],
      );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "conversation_id": conversationId,
    "error": error,
    "event_id": eventId,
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

class UploadChunkParams {
  final String clientMessageId;
  final String dataBase64;
  final int offset;

  UploadChunkParams({
    required this.clientMessageId,
    required this.dataBase64,
    required this.offset,
  });

  factory UploadChunkParams.fromJson(Map<String, dynamic> json) =>
      UploadChunkParams(
        clientMessageId: json["client_message_id"],
        dataBase64: json["data_base64"],
        offset: json["offset"],
      );

  Map<String, dynamic> toJson() => {
    "client_message_id": clientMessageId,
    "data_base64": dataBase64,
    "offset": offset,
  };
}

class UploadChunkResult {
  final int nextOffset;

  UploadChunkResult({required this.nextOffset});

  factory UploadChunkResult.fromJson(Map<String, dynamic> json) =>
      UploadChunkResult(nextOffset: json["next_offset"]);

  Map<String, dynamic> toJson() => {"next_offset": nextOffset};
}

class VisibilityParams {
  final String? conversationId;
  final List<String> previews;

  VisibilityParams({required this.conversationId, required this.previews});

  factory VisibilityParams.fromJson(Map<String, dynamic> json) =>
      VisibilityParams(
        conversationId: json["conversation_id"],
        previews: List<String>.from(json["previews"].map((x) => x)),
      );

  Map<String, dynamic> toJson() => {
    "conversation_id": conversationId,
    "previews": List<dynamic>.from(previews.map((x) => x)),
  };
}

class EnumValues<T> {
  Map<String, T> map;
  late Map<T, String> reverseMap;

  EnumValues(this.map);

  Map<T, String> get reverse {
    reverseMap = map.map((k, v) => MapEntry(v, k));
    return reverseMap;
  }
}
