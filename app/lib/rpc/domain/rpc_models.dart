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
final class RpcServerEvent {
  new({required this.method, required Map<String, Object?> params})
    : params = Map<String, Object?>.unmodifiable(params);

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
