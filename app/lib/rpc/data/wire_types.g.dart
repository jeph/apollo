// To parse this JSON data, do
//
//     final apolloWireSchema = apolloWireSchemaFromJson(jsonString);

import 'dart:convert';

ApolloWireSchema apolloWireSchemaFromJson(String str) =>
    ApolloWireSchema.fromJson(json.decode(str));

String apolloWireSchemaToJson(ApolloWireSchema data) =>
    json.encode(data.toJson());

class ApolloWireSchema {
  final HelloParams helloParams;
  final HelloResult helloResult;
  final MessageEventParams messageEventParams;
  final PairParams pairParams;
  final PairResult pairResult;
  final RpcErrorData rpcErrorData;
  final SendParams sendParams;
  final SendResult sendResult;
  final TurnEventParams turnEventParams;

  ApolloWireSchema({
    required this.helloParams,
    required this.helloResult,
    required this.messageEventParams,
    required this.pairParams,
    required this.pairResult,
    required this.rpcErrorData,
    required this.sendParams,
    required this.sendResult,
    required this.turnEventParams,
  });

  factory ApolloWireSchema.fromJson(Map<String, dynamic> json) =>
      ApolloWireSchema(
        helloParams: HelloParams.fromJson(json["hello_params"]),
        helloResult: HelloResult.fromJson(json["hello_result"]),
        messageEventParams: MessageEventParams.fromJson(
          json["message_event_params"],
        ),
        pairParams: PairParams.fromJson(json["pair_params"]),
        pairResult: PairResult.fromJson(json["pair_result"]),
        rpcErrorData: RpcErrorData.fromJson(json["rpc_error_data"]),
        sendParams: SendParams.fromJson(json["send_params"]),
        sendResult: SendResult.fromJson(json["send_result"]),
        turnEventParams: TurnEventParams.fromJson(json["turn_event_params"]),
      );

  Map<String, dynamic> toJson() => {
    "hello_params": helloParams.toJson(),
    "hello_result": helloResult.toJson(),
    "message_event_params": messageEventParams.toJson(),
    "pair_params": pairParams.toJson(),
    "pair_result": pairResult.toJson(),
    "rpc_error_data": rpcErrorData.toJson(),
    "send_params": sendParams.toJson(),
    "send_result": sendResult.toJson(),
    "turn_event_params": turnEventParams.toJson(),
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

enum WireMessageRole { ASSISTANT, USER }

final wireMessageRoleValues = EnumValues({
  "assistant": WireMessageRole.ASSISTANT,
  "user": WireMessageRole.USER,
});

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
