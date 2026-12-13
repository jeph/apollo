import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:win32/win32.dart' show WindowsException;

const String secureStorageKeyRelayUrl = 'apollo.v1.relay_url';
const String secureStorageKeyMailboxId = 'apollo.v1.mailbox_id';
const String secureStorageKeyPluginPublicKey = 'apollo.v1.plugin_public_key';
const String secureStorageKeyDeviceId = 'apollo.v1.device_id';
const String secureStorageKeyDeviceSecret = 'apollo.v1.device_secret';
const String secureStorageKeyPreviewKey = 'apollo.v1.preview_key';
const String secureStorageKeyGatewayFingerprint =
    'apollo.v1.gateway_fingerprint';
const String secureStorageKeyDeviceName = 'apollo.v1.device_name';

const List<String> _allCredentialKeys = [
  secureStorageKeyRelayUrl,
  secureStorageKeyMailboxId,
  secureStorageKeyPluginPublicKey,
  secureStorageKeyDeviceId,
  secureStorageKeyDeviceSecret,
  secureStorageKeyPreviewKey,
  secureStorageKeyGatewayFingerprint,
  secureStorageKeyDeviceName,
];

final class SecureStorageCredentialRepository
    implements GatewayCredentialRepository {
  const new({required this._storage, this._previewGroup});

  final FlutterSecureStorage _storage;
  final String? _previewGroup;

  IOSOptions? get _previewOptions {
    final group = _previewGroup;
    if (group == null) return null;
    return IOSOptions(
      groupId: group,
      accountName: group,
      accessibility: KeychainAccessibility.first_unlock_this_device,
    );
  }

  Future<String?> _readPreviewKey() async {
    final options = _previewOptions;
    final stored = await _storage.read(
      key: secureStorageKeyPreviewKey,
      iOptions: options,
    );
    if (stored != null || options == null) return stored;
    final original = await _storage.read(key: secureStorageKeyPreviewKey);
    if (original == null) return null;
    await _storage.write(
      key: secureStorageKeyPreviewKey,
      value: original,
      iOptions: options,
    );
    await _storage.delete(key: secureStorageKeyPreviewKey);
    return original;
  }

  @override
  Future<PairedGateway?> load() async {
    final values = await Future.wait([
      _storage.read(key: secureStorageKeyRelayUrl),
      _storage.read(key: secureStorageKeyMailboxId),
      _storage.read(key: secureStorageKeyPluginPublicKey),
      _storage.read(key: secureStorageKeyDeviceId),
      _storage.read(key: secureStorageKeyDeviceSecret),
      _readPreviewKey(),
      _storage.read(key: secureStorageKeyGatewayFingerprint),
      _storage.read(key: secureStorageKeyDeviceName),
    ]);

    final rawRelayUrl = values[0];
    final mailboxId = values[1];
    final rawPublicKey = values[2];
    final deviceId = values[3];
    final rawDeviceSecret = values[4];
    final rawPreviewKey = values[5];
    final fingerprint = values[6];
    final deviceName = values[7];

    if (rawRelayUrl == null ||
        mailboxId == null ||
        rawPublicKey == null ||
        deviceId == null ||
        rawDeviceSecret == null ||
        rawPreviewKey == null ||
        fingerprint == null ||
        deviceName == null) {
      return null;
    }

    final relayUri = Uri.tryParse(rawRelayUrl);
    if (relayUri == null || relayUri.host.isEmpty) {
      return null;
    }

    final pluginPublicKey = tryDecodeBase64UrlFixedLength(
      rawPublicKey,
      pairingKeyByteLength,
    );
    final deviceSecret = tryDecodeBase64UrlFixedLength(
      rawDeviceSecret,
      pairingKeyByteLength,
    );
    final previewKey = tryDecodeBase64UrlFixedLength(
      rawPreviewKey,
      pairingKeyByteLength,
    );
    if (pluginPublicKey == null ||
        deviceSecret == null ||
        previewKey == null ||
        mailboxId.trim().isEmpty ||
        deviceId.trim().isEmpty) {
      return null;
    }

    return PairedGateway(
      relayUri: relayUri,
      mailboxId: mailboxId,
      pluginPublicKey: pluginPublicKey,
      deviceId: deviceId,
      deviceSecret: deviceSecret,
      previewKey: previewKey,
      gatewayFingerprint: fingerprint,
      deviceName: deviceName,
    );
  }

  @override
  Future<void> save(PairedGateway gateway) async {
    try {
      await _writeCredentials(gateway);
    } on PlatformException {
      throw const CredentialStorageException();
    } on WindowsException {
      throw const CredentialStorageException();
    }
  }

  Future<void> _writeCredentials(PairedGateway gateway) async {
    await Future.wait([
      _storage.write(
        key: secureStorageKeyRelayUrl,
        value: gateway.relayUri.toString(),
      ),
      _storage.write(key: secureStorageKeyMailboxId, value: gateway.mailboxId),
      _storage.write(
        key: secureStorageKeyPluginPublicKey,
        value: encodeBase64UrlPadded(gateway.pluginPublicKey),
      ),
      _storage.write(key: secureStorageKeyDeviceId, value: gateway.deviceId),
      _storage.write(
        key: secureStorageKeyDeviceSecret,
        value: encodeBase64UrlPadded(gateway.deviceSecret),
      ),
      _storage.write(
        key: secureStorageKeyPreviewKey,
        value: encodeBase64UrlPadded(gateway.previewKey),
        iOptions: _previewOptions,
      ),
      _storage.write(
        key: secureStorageKeyGatewayFingerprint,
        value: gateway.gatewayFingerprint,
      ),
      _storage.write(
        key: secureStorageKeyDeviceName,
        value: gateway.deviceName,
      ),
    ]);
  }

  @override
  Future<void> clear() async {
    await Future.wait([
      for (final key in _allCredentialKeys) _storage.delete(key: key),
      if (_previewOptions case final options?)
        _storage.delete(key: secureStorageKeyPreviewKey, iOptions: options),
    ]);
  }
}
