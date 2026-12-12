import 'dart:convert';
import 'dart:typed_data';

String encodeBase64UrlNoPad(Uint8List bytes) {
  return base64Url.encode(bytes).replaceAll('=', '');
}

String encodeBase64UrlPadded(Uint8List bytes) {
  return base64Url.encode(bytes);
}

Uint8List decodeBase64Url(String raw) {
  if (raw.isEmpty) {
    throw const FormatException('base64url input must not be empty');
  }
  return Uint8List.fromList(base64Url.decode(base64Url.normalize(raw)));
}

Uint8List decodeBase64UrlFixedLength(String raw, int expectedLength) {
  final bytes = decodeBase64Url(raw);
  if (bytes.length != expectedLength) {
    throw FormatException(
      'expected $expectedLength bytes, got ${bytes.length}',
    );
  }
  return bytes;
}

Uint8List? tryDecodeBase64UrlFixedLength(String raw, int expectedLength) {
  try {
    return decodeBase64UrlFixedLength(raw, expectedLength);
  } on FormatException {
    return null;
  }
}
