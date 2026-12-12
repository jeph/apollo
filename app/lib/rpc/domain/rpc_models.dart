import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:meta/meta.dart';

@immutable
final class HelloInfo {
  const new({
    required this.protocolVersion,
    required this.pluginVersion,
    required this.minProtocolVersion,
    required this.maxProtocolVersion,
  });

  final int protocolVersion;
  final String pluginVersion;
  final int minProtocolVersion;
  final int maxProtocolVersion;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is HelloInfo &&
            other.protocolVersion == protocolVersion &&
            other.pluginVersion == pluginVersion &&
            other.minProtocolVersion == minProtocolVersion &&
            other.maxProtocolVersion == maxProtocolVersion);
  }

  @override
  int get hashCode => Object.hash(
    protocolVersion,
    pluginVersion,
    minProtocolVersion,
    maxProtocolVersion,
  );

  @override
  String toString() =>
      'HelloInfo(protocolVersion: $protocolVersion, '
      'pluginVersion: $pluginVersion, '
      'minProtocolVersion: $minProtocolVersion, '
      'maxProtocolVersion: $maxProtocolVersion)';
}

@immutable
final class PairCredentials {
  const new({
    required this.deviceId,
    required this.deviceSecret,
    required this.previewKey,
  });

  final String deviceId;
  final String deviceSecret;
  final String previewKey;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PairCredentials &&
            other.deviceId == deviceId &&
            other.deviceSecret == deviceSecret &&
            other.previewKey == previewKey);
  }

  @override
  int get hashCode => Object.hash(deviceId, deviceSecret, previewKey);

  @override
  String toString() => 'PairCredentials(deviceId: $deviceId)';
}

@immutable
final class SendReceipt {
  const new({
    required this.conversationId,
    required this.clientMessageId,
    required this.deduplicated,
  });

  final String conversationId;
  final String clientMessageId;
  final bool deduplicated;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SendReceipt &&
            other.conversationId == conversationId &&
            other.clientMessageId == clientMessageId &&
            other.deduplicated == deduplicated);
  }

  @override
  int get hashCode =>
      Object.hash(conversationId, clientMessageId, deduplicated);

  @override
  String toString() =>
      'SendReceipt(conversationId: $conversationId, '
      'clientMessageId: $clientMessageId, deduplicated: $deduplicated)';
}

@immutable
final class StopReceipt {
  const new({required this.conversationId, required this.stopped});

  final String conversationId;
  final bool stopped;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StopReceipt &&
            other.conversationId == conversationId &&
            other.stopped == stopped);
  }

  @override
  int get hashCode => Object.hash(conversationId, stopped);

  @override
  String toString() =>
      'StopReceipt(conversationId: $conversationId, stopped: $stopped)';
}

enum RpcTurnStatus { started, finished, stopped, failed }

enum RpcMessageRole { user, assistant }

@immutable
sealed class RpcServerEvent {
  const new();

  String get method;
}

@immutable
final class TurnServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.status,
    required this.timestampMs,
    this.clientMessageId,
    this.error,
  });

  final String conversationId;
  final RpcTurnStatus status;
  final int timestampMs;
  final String? clientMessageId;
  final String? error;

  @override
  String get method => rpcEventTurn;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is TurnServerEvent &&
            other.conversationId == conversationId &&
            other.status == status &&
            other.timestampMs == timestampMs &&
            other.clientMessageId == clientMessageId &&
            other.error == error);
  }

  @override
  int get hashCode =>
      Object.hash(conversationId, status, timestampMs, clientMessageId, error);

  @override
  String toString() =>
      'TurnServerEvent(conversationId: $conversationId, status: $status, '
      'timestampMs: $timestampMs, clientMessageId: $clientMessageId, '
      'error: $error)';
}

@immutable
final class MessageServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.role,
    required this.content,
    required this.timestampMs,
    this.messageId,
    this.clientMessageId,
  });

  final String conversationId;
  final RpcMessageRole role;
  final String content;
  final int timestampMs;
  final int? messageId;
  final String? clientMessageId;

  @override
  String get method => rpcEventMessage;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is MessageServerEvent &&
            other.conversationId == conversationId &&
            other.role == role &&
            other.content == content &&
            other.timestampMs == timestampMs &&
            other.messageId == messageId &&
            other.clientMessageId == clientMessageId);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    role,
    content,
    timestampMs,
    messageId,
    clientMessageId,
  );

  @override
  String toString() =>
      'MessageServerEvent(conversationId: $conversationId, role: $role, '
      'timestampMs: $timestampMs, messageId: $messageId, '
      'clientMessageId: $clientMessageId)';
}

@immutable
final class DeltaServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.delta,
    required this.timestampMs,
    this.reset = false,
  });

  final String conversationId;
  final String delta;
  final int timestampMs;
  final bool reset;

  @override
  String get method => rpcEventDelta;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is DeltaServerEvent &&
            other.conversationId == conversationId &&
            other.delta == delta &&
            other.timestampMs == timestampMs &&
            other.reset == reset);
  }

  @override
  int get hashCode => Object.hash(conversationId, delta, timestampMs, reset);

  @override
  String toString() =>
      'DeltaServerEvent(conversationId: $conversationId, '
      'timestampMs: $timestampMs, reset: $reset)';
}

@immutable
final class UnknownServerEvent extends RpcServerEvent {
  new({required this.method, required Map<String, Object?> params})
    : params = Map<String, Object?>.unmodifiable(params);

  @override
  final String method;
  final Map<String, Object?> params;
}

@immutable
final class RelayConnectionTarget {
  new({required this.relayUri, required String mailboxId, String? deviceId})
    : mailboxId = mailboxId.trim(),
      deviceId = deviceId?.trim() {
    if (this.mailboxId.isEmpty) {
      throw ArgumentError.value(mailboxId, 'mailboxId', 'must not be empty');
    }
    if (this.deviceId != null && this.deviceId!.isEmpty) {
      throw ArgumentError.value(
        deviceId,
        'deviceId',
        'must not be blank when provided',
      );
    }
  }

  final Uri relayUri;
  final String mailboxId;
  final String? deviceId;

  Uri toWebSocketUri() {
    final wsScheme = switch (relayUri.scheme.toLowerCase()) {
      'http' || 'ws' => 'ws',
      'https' || 'wss' => 'wss',
      final other => throw ArgumentError.value(
        other,
        'relayUri.scheme',
        'must be ws, wss, http, or https',
      ),
    };

    final basePath = relayUri.path.endsWith('/')
        ? relayUri.path.substring(0, relayUri.path.length - 1)
        : relayUri.path;
    final fullPath = '$basePath$relayAppPathPrefix/$mailboxId';
    final queryParameters = deviceId == null
        ? null
        : <String, String>{relayDeviceIdQueryParam: deviceId!};

    return relayUri.replace(
      scheme: wsScheme,
      path: fullPath,
      queryParameters: queryParameters,
    );
  }
}
