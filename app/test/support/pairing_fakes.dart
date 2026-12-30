import 'dart:typed_data';

import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/domain/pairing_service.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';

final class MemoryGatewayCredentialRepository
    implements GatewayCredentialRepository {
  new([this.stored]);

  PairedGateway? stored;
  int clearCalls = 0;

  @override
  Future<PairedGateway?> load() async => stored;

  @override
  Future<void> save(PairedGateway gateway) async {
    stored = gateway;
  }

  @override
  Future<void> clear() async {
    clearCalls += 1;
    stored = null;
  }
}

final class FixedDeviceNameProvider implements DeviceNameProvider {
  const new([this._name = 'Test iPhone']);

  final String _name;

  @override
  String resolveDeviceName() => _name;
}

final class FakeLocalNetwork implements LocalNetworkAccess {
  new({required this.isAllowed, this.allowsInSettings = false});

  bool isAllowed;
  final bool allowsInSettings;
  final List<String> requestedHosts = [];

  @override
  Future<bool> request(String host) async {
    requestedHosts.add(host);
    return isAllowed;
  }

  @override
  Future<bool> openSettings() async => isAllowed = allowsInSettings;
}

typedef PairCallback = Future<PairCredentials> Function(
  PairingCode code,
  String deviceName,
);

typedef VerifyCallback = Future<GatewaySessionCheck> Function(
  PairedGateway gateway,
);

final class StubPairingGatewayConnector implements PairingGatewayConnector {
  new({PairCallback? onPair, VerifyCallback? onVerify})
    : _onPair = onPair ?? _defaultPair,
      _onVerify = onVerify ?? _defaultVerify;

  final PairCallback _onPair;
  final VerifyCallback _onVerify;
  int verifications = 0;

  static Future<PairCredentials> _defaultPair(
    PairingCode code,
    String deviceName,
  ) async {
    return PairCredentials(
      deviceId: 'dev-test-1',
      deviceSecret: encodeBase64UrlPadded(
        Uint8List.fromList(List<int>.filled(32, 0x33)),
      ),
      previewKey: encodeBase64UrlPadded(
        Uint8List.fromList(List<int>.filled(32, 0x44)),
      ),
    );
  }

  static Future<GatewaySessionCheck> _defaultVerify(
    PairedGateway gateway,
  ) async {
    return const GatewayConnected();
  }

  @override
  Future<PairCredentials> pair({
    required PairingCode code,
    required String deviceName,
  }) {
    return _onPair(code, deviceName);
  }

  @override
  Future<GatewaySessionCheck> verifyPairedGateway(PairedGateway gateway) {
    verifications++;
    return _onVerify(gateway);
  }
}

Future<String> buildValidPairingCodeUri({
  String relayUrl = 'wss://relay.example.com',
  Uint8List? publicKey,
  Uint8List? pairingSecret,
  String challengeId = 'q83vEjRWeJCrze8SNFZ4kA',
  String? relayPassword,
}) async {
  final pk = publicKey ?? Uint8List.fromList(List<int>.filled(32, 0x11));
  final psk = pairingSecret ?? Uint8List.fromList(List<int>.filled(32, 0x22));
  final mailbox = await deriveMailboxId(
    publicKey: pk,
    sha256: CryptographySha256Digest(),
  );
  return Uri(
    scheme: pairingUriScheme,
    host: pairingUriHost,
    queryParameters: {
      pairingParamVersion: '$pairingCodeVersion',
      pairingParamRelay: relayUrl,
      pairingParamMailbox: mailbox,
      pairingParamPublicKey: encodeBase64UrlNoPad(pk),
      pairingParamPsk: encodeBase64UrlNoPad(psk),
      pairingParamChallenge: challengeId,
      pairingParamRelayPassword: ?relayPassword,
    },
  ).toString();
}

PairedGateway buildTestPairedGateway({
  Uri? relayUri,
  String deviceId = 'dev-paired-1',
  String? relayPassword,
}) {
  return PairedGateway(
    relayUri: relayUri ?? Uri.parse('wss://relay.example.com'),
    mailboxId: 'mailbox-test-id',
    pluginPublicKey: Uint8List.fromList(List<int>.filled(32, 0x11)),
    deviceId: deviceId,
    deviceSecret: Uint8List.fromList(List<int>.filled(32, 0x33)),
    previewKey: Uint8List.fromList(List<int>.filled(32, 0x44)),
    gatewayFingerprint: '3F9AC21B77E04D18',
    relayPassword: relayPassword,
  );
}

PairingService buildTestPairingService({
  MemoryGatewayCredentialRepository? repository,
  PairingGatewayConnector? connector,
  bool allowCleartextRelay = true,
  LocalNetworkAccess? localNetwork,
}) {
  return PairingService(
    credentialRepository: repository ?? MemoryGatewayCredentialRepository(),
    gatewayConnector: connector ?? StubPairingGatewayConnector(),
    sha256: CryptographySha256Digest(),
    deviceNameProvider: const FixedDeviceNameProvider(),
    allowCleartextRelay: allowCleartextRelay,
    localNetwork: localNetwork,
  );
}
