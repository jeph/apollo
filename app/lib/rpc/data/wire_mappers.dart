import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:json_rpc_2/error_code.dart' as json_rpc_error_code;

const _reasonUnsupportedProtocolVersion = 'unsupported_protocol_version';
const _reasonPairingUnavailable = 'pairing_unavailable';
const _reasonPairingExpired = 'pairing_expired';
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

ApolloRpcException mapRpcErrorToDomain({
  required int code,
  required String message,
  required Object? data,
}) {
  final errorData = _tryParseErrorData(data);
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
    _reasonInvalidParams => InvalidRpcParamsException(errorData.details),
    _ => RpcTransportException(errorData.details, errorCode: code),
  };
}

RpcErrorData? _tryParseErrorData(Object? data) {
  final normalized = tryAsStringKeyedMap(data);
  if (normalized == null) {
    return null;
  }
  try {
    return RpcErrorData.fromJson(normalized);
  } on Object {
    return null;
  }
}
