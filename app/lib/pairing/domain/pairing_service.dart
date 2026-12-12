import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';

sealed class PairingAttemptResult {
  const new();
}

final class PairingSucceeded extends PairingAttemptResult {
  const new(this.gateway);

  final PairedGateway gateway;
}

final class PairingCodeInvalid extends PairingAttemptResult {
  const new(this.message);

  final String message;
}

final class PairingCodeExpired extends PairingAttemptResult {
  const new();
}

final class PairingVersionMismatch extends PairingAttemptResult {
  const new(this.mismatch);

  final ProtocolMismatch mismatch;
}

final class PairingConnectionFailed extends PairingAttemptResult {
  const new(this.message);

  final String message;
}

final class PairingService {
  const new({
    required this._credentialRepository,
    required this._gatewayConnector,
    required this._sha256,
    required this._deviceNameProvider,
    required this._allowCleartextRelay,
    this._protocolVersion = apolloProtocolVersion,
  });

  final GatewayCredentialRepository _credentialRepository;
  final PairingGatewayConnector _gatewayConnector;
  final Sha256Digest _sha256;
  final DeviceNameProvider _deviceNameProvider;
  final bool _allowCleartextRelay;
  final int _protocolVersion;

  Future<PairedGateway?> loadPairedGateway() {
    return _credentialRepository.load();
  }

  Future<PairingAttemptResult> pairWithCode(
    String rawCode, {
    String? customDeviceName,
  }) async {
    final PairingCode code;
    try {
      code = await PairingCode.parse(
        rawCode,
        allowCleartextRelay: _allowCleartextRelay,
        sha256: _sha256,
      );
    } on InvalidPairingCodeException catch (error) {
      return PairingCodeInvalid(error.message);
    }

    final deviceName = _resolveDeviceName(customDeviceName);
    final PairHandshakeResult handshakeResult;
    try {
      handshakeResult = await _gatewayConnector.pair(
        code: code,
        deviceName: deviceName,
      );
    } on UnsupportedProtocolVersionException catch (error) {
      return PairingVersionMismatch(
        ProtocolMismatch(
          appProtocolVersion: _protocolVersion,
          pluginMinProtocolVersion: error.minProtocolVersion,
          pluginMaxProtocolVersion: error.maxProtocolVersion,
        ),
      );
    } on PairingExpiredException {
      return const PairingCodeExpired();
    } on PairingUnavailableException {
      return const PairingCodeExpired();
    } on NoiseHandshakeFailedException {
      return const PairingCodeExpired();
    } on NoiseAuthenticationException {
      return const PairingCodeExpired();
    } on RpcTransportException catch (error) {
      return PairingConnectionFailed(error.message);
    } on ApolloRpcException catch (error) {
      return PairingConnectionFailed(error.message);
    }

    final deviceSecret = tryDecodeBase64UrlFixedLength(
      handshakeResult.credentials.deviceSecret,
      pairingKeyByteLength,
    );
    final previewKey = tryDecodeBase64UrlFixedLength(
      handshakeResult.credentials.previewKey,
      pairingKeyByteLength,
    );
    if (deviceSecret == null || previewKey == null) {
      return const PairingConnectionFailed(
        'Gateway returned invalid pairing credentials.',
      );
    }

    final fingerprint = await deriveGatewayFingerprint(
      publicKey: code.pluginPublicKey,
      sha256: _sha256,
    );
    final gateway = PairedGateway(
      relayUri: code.relayUri,
      mailboxId: code.mailboxId,
      pluginPublicKey: code.pluginPublicKey,
      deviceId: handshakeResult.credentials.deviceId,
      deviceSecret: deviceSecret,
      previewKey: previewKey,
      gatewayFingerprint: fingerprint,
      deviceName: deviceName,
    );
    await _credentialRepository.save(gateway);
    return PairingSucceeded(gateway);
  }

  Future<GatewaySessionCheck> verifyConnection(PairedGateway gateway) {
    return _gatewayConnector.verifyPairedGateway(gateway);
  }

  Future<void> unpair() {
    return _credentialRepository.clear();
  }

  String _resolveDeviceName(String? customDeviceName) {
    final trimmed = customDeviceName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
    final resolved = _deviceNameProvider.resolveDeviceName().trim();
    return resolved.isEmpty ? defaultDeviceName : resolved;
  }
}
