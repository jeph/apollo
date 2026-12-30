import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';

sealed class const PairingAttemptResult();

final class const PairingSucceeded(final PairedGateway gateway)
    extends PairingAttemptResult;

final class const PairingCodeInvalid(final String message)
    extends PairingAttemptResult;

final class const PairingCodeExpired() extends PairingAttemptResult;

final class const PairingVersionMismatch(final ProtocolMismatch mismatch)
    extends PairingAttemptResult;

final class const PairingLocalNetworkBlocked() extends PairingAttemptResult;

final class const PairingConnectionFailed(final String message)
    extends PairingAttemptResult;

final class const PairingService({
  required final GatewayCredentialRepository _credentialRepository,
  required final PairingGatewayConnector _gatewayConnector,
  required final Sha256Digest _sha256,
  required final DeviceNameProvider _deviceNameProvider,
  required final bool _allowCleartextRelay,
  final LocalNetworkAccess? _localNetwork,
}) {
  Future<PairedGateway?> loadPairedGateway() {
    return _credentialRepository.load();
  }

  Future<PairingAttemptResult> pairWithCode(String rawCode) async {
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
    if (!await _mayReach(code.relayUri)) {
      return const PairingLocalNetworkBlocked();
    }

    final deviceName = _deviceNameProvider.resolveDeviceName();
    final PairCredentials credentials;
    try {
      credentials = await _gatewayConnector.pair(
        code: code,
        deviceName: deviceName,
      );
    } on UnsupportedProtocolVersionException catch (error) {
      return PairingVersionMismatch(
        ProtocolMismatch(pluginProtocolVersion: error.protocolVersion),
      );
    } on PairingUnavailableException {
      return const PairingCodeExpired();
    } on UnauthorizedRpcException {
      return const PairingCodeExpired();
    } on ApolloRpcException catch (error) {
      return PairingConnectionFailed(error.message);
    }

    final deviceSecret = tryDecodeBase64UrlFixedLength(
      credentials.deviceSecret,
      pairingKeyByteLength,
    );
    final previewKey = tryDecodeBase64UrlFixedLength(
      credentials.previewKey,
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
      deviceId: credentials.deviceId,
      deviceSecret: deviceSecret,
      previewKey: previewKey,
      gatewayFingerprint: fingerprint,
      relayPassword: code.relayPassword,
    );
    await _credentialRepository.save(gateway);
    return PairingSucceeded(gateway);
  }

  Future<bool> _mayReach(Uri relay) async =>
      await _localNetwork?.request(relay.host) ?? true;

  Future<bool> requestLocalNetwork(PairedGateway gateway) =>
      _mayReach(gateway.relayUri);

  Future<bool> openLocalNetworkSettings() async =>
      await _localNetwork?.openSettings() ?? true;

  Future<GatewaySessionCheck> verifyConnection(PairedGateway gateway) {
    return _gatewayConnector.verifyPairedGateway(gateway);
  }

  Future<void> unpair() {
    return _credentialRepository.clear();
  }
}
