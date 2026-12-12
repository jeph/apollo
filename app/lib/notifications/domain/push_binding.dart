import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';

const _nonceBytes = 32;
final _fidPattern = RegExp(r'^[a-zA-Z0-9_-]{22}$');

bool validInstallationId(String fid) => _fidPattern.hasMatch(fid);

bool validPushNonce(String value) {
  if (value.length != 43) return false;
  final bytes = tryDecodeBase64UrlFixedLength(value, _nonceBytes);
  return bytes != null && encodeBase64UrlNoPad(bytes) == value;
}

String newPushRequestId(Random random) {
  final bytes = Uint8List(_nonceBytes);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = random.nextInt(256);
  }
  return encodeBase64UrlNoPad(bytes);
}

final class PushBinding {
  const new(this._sha256);

  final Sha256Digest _sha256;

  Future<String> pairing(String mailboxId, String deviceId) =>
      _digest('apollo-pairing-v1\n$mailboxId\n$deviceId');

  Future<String> request(PairedGateway gateway, String fid, String requestId) =>
      _digest(
        'apollo-push-v1\n${gateway.mailboxId}\n${gateway.deviceId}\n'
        '$fid\n$requestId',
      );

  Future<String> installation(String fid) => _digest('apollo-fid-v1\n$fid');

  Future<String> _digest(String value) async =>
      encodeBase64UrlNoPad(await _sha256.hash(utf8.encode(value)));
}
