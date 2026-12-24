import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:apollo/shared/hex.dart';
import 'package:meta/meta.dart';

final class InvalidPairingCodeException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'InvalidPairingCodeException: $message';
}

Future<String> deriveMailboxId({
  required Uint8List publicKey,
  required Sha256Digest sha256,
}) async {
  final prefix = utf8.encode(mailboxIdDomainSeparator);
  final input = Uint8List(prefix.length + publicKey.length)
    ..setRange(0, prefix.length, prefix)
    ..setRange(prefix.length, prefix.length + publicKey.length, publicKey);
  final digest = await sha256.hash(input);
  return encodeBase64UrlNoPad(digest);
}

Future<String> deriveGatewayFingerprint({
  required Uint8List publicKey,
  required Sha256Digest sha256,
}) async {
  final digest = await sha256.hash(publicKey);
  return encodeLowerHex(digest)
      .substring(0, gatewayFingerprintHexLength)
      .toUpperCase();
}

String formatGatewayFingerprint(String hex) {
  final cleaned = hex.replaceAll(' ', '').toUpperCase();
  final groups = <String>[];
  for (var i = 0; i < cleaned.length; i += 4) {
    final end = (i + 4).clamp(0, cleaned.length);
    groups.add(cleaned.substring(i, end));
  }
  return groups.join(' ');
}

@immutable
final class PairingCode {
  const new({
    required this.version,
    required this.relayUri,
    required this.mailboxId,
    required this.pluginPublicKey,
    required this.pairingSecret,
    required this.challengeId,
    this.relayPassword,
  });

  final int version;
  final Uri relayUri;
  final String mailboxId;
  final Uint8List pluginPublicKey;
  final Uint8List pairingSecret;
  final String challengeId;
  final String? relayPassword;

  static Future<PairingCode> parse(
    String raw, {
    required bool allowCleartextRelay,
    required Sha256Digest sha256,
  }) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const InvalidPairingCodeException(
        'Paste or scan a pairing code from Hermes.',
      );
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme != pairingUriScheme ||
        uri.host != pairingUriHost) {
      throw const InvalidPairingCodeException(
        'That does not look like an Apollo pairing code.',
      );
    }
    if ((uri.path.isNotEmpty && uri.path != '/') || uri.hasFragment) {
      throw const InvalidPairingCodeException(
        'Pairing code contains unexpected path or fragment.',
      );
    }

    final Map<String, List<String>> params;
    try {
      params = uri.queryParametersAll;
    } on FormatException {
      throw const InvalidPairingCodeException(
        'Pairing code contains invalid text.',
      );
    }
    final rawVersion = _requireSingleParam(params, pairingParamVersion);
    final rawRelay = _requireSingleParam(params, pairingParamRelay);
    final mailboxId = _requireSingleParam(params, pairingParamMailbox);
    final rawPublicKey = _requireSingleParam(params, pairingParamPublicKey);
    final rawPsk = _requireSingleParam(params, pairingParamPsk);

    final version = int.tryParse(rawVersion);
    if (version == null) {
      throw const InvalidPairingCodeException(
        'Pairing code version is invalid.',
      );
    }
    if (version != pairingCodeVersion) {
      throw InvalidPairingCodeException(
        'Unsupported pairing code version $version.',
      );
    }

    final relayUri = _parseRelayUri(
      rawRelay,
      allowCleartextRelay: allowCleartextRelay,
    );
    final pluginPublicKey = _decodeFixedKey(rawPublicKey, 'public key');
    final pairingSecret = _decodeFixedKey(rawPsk, 'pairing secret');
    final challengeId = _requireSingleParam(params, pairingParamChallenge);
    if (!_isChallengeId(challengeId)) {
      throw const InvalidPairingCodeException(
        'Pairing code challenge is invalid.',
      );
    }
    final relayPassword = params.containsKey(pairingParamRelayPassword)
        ? _requireSingleParam(params, pairingParamRelayPassword)
        : null;

    final expectedMailbox = await deriveMailboxId(
      publicKey: pluginPublicKey,
      sha256: sha256,
    );
    if (mailboxId != expectedMailbox) {
      throw const InvalidPairingCodeException(
        'Pairing code mailbox does not match the gateway key.',
      );
    }

    return PairingCode(
      version: version,
      relayUri: relayUri,
      mailboxId: mailboxId,
      pluginPublicKey: pluginPublicKey,
      pairingSecret: pairingSecret,
      challengeId: challengeId,
      relayPassword: relayPassword,
    );
  }

  static bool _isChallengeId(String raw) {
    final bytes = tryDecodeBase64UrlFixedLength(
      raw,
      pairingChallengeIdByteLength,
    );
    return bytes != null && encodeBase64UrlNoPad(bytes) == raw;
  }

  static String _requireSingleParam(
    Map<String, List<String>> params,
    String key,
  ) {
    final values = params[key];
    if (values == null || values.length != 1 || values.first.isEmpty) {
      throw InvalidPairingCodeException('Pairing code is missing "$key".');
    }
    return values.first;
  }

  static Uri _parseRelayUri(
    String rawRelay, {
    required bool allowCleartextRelay,
  }) {
    final normalized = rawRelay.trim().replaceFirst(RegExp(r'/+$'), '');
    final parsed = Uri.tryParse(normalized);
    if (parsed == null || parsed.host.isEmpty) {
      throw const InvalidPairingCodeException(
        'Pairing code relay address is invalid.',
      );
    }
    final scheme = parsed.scheme.toLowerCase();
    if (scheme != 'ws' && scheme != 'wss') {
      throw const InvalidPairingCodeException(
        'Pairing code relay address must use ws:// or wss://.',
      );
    }
    if (scheme == 'ws' && !allowCleartextRelay) {
      throw const InvalidPairingCodeException(
        'Relay address must use wss:// in production builds.',
      );
    }
    if (parsed.hasQuery || parsed.hasFragment) {
      throw const InvalidPairingCodeException(
        'Pairing code relay address must not include a query or fragment.',
      );
    }
    return parsed;
  }

  static Uint8List _decodeFixedKey(String raw, String label) {
    final bytes = tryDecodeBase64UrlFixedLength(raw, pairingKeyByteLength);
    if (bytes == null) {
      throw InvalidPairingCodeException('Pairing code $label is invalid.');
    }
    return bytes;
  }
}
