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
  final PairParams pairParams;
  final PairResult pairResult;
  final RpcErrorData rpcErrorData;

  ApolloWireSchema({
    required this.helloParams,
    required this.helloResult,
    required this.pairParams,
    required this.pairResult,
    required this.rpcErrorData,
  });

  factory ApolloWireSchema.fromJson(Map<String, dynamic> json) =>
      ApolloWireSchema(
        helloParams: HelloParams.fromJson(json["hello_params"]),
        helloResult: HelloResult.fromJson(json["hello_result"]),
        pairParams: PairParams.fromJson(json["pair_params"]),
        pairResult: PairResult.fromJson(json["pair_result"]),
        rpcErrorData: RpcErrorData.fromJson(json["rpc_error_data"]),
      );

  Map<String, dynamic> toJson() => {
    "hello_params": helloParams.toJson(),
    "hello_result": helloResult.toJson(),
    "pair_params": pairParams.toJson(),
    "pair_result": pairResult.toJson(),
    "rpc_error_data": rpcErrorData.toJson(),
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
