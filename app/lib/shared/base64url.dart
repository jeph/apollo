import 'dart:convert';
import 'dart:typed_data';

String encodeBase64UrlNoPad(Uint8List bytes) {
  return base64Url.encode(bytes).replaceAll('=', '');
}

String encodeBase64UrlPadded(Uint8List bytes) {
  return base64Url.encode(bytes);
}

Uint8List decodeBase64Url(String raw) {
  return Uint8List.fromList(base64Url.decode(base64Url.normalize(raw)));
}

Uint8List? tryDecodeBase64UrlFixedLength(String raw, int expectedLength) {
  try {
    final bytes = decodeBase64Url(raw);
    return bytes.length == expectedLength ? bytes : null;
  } on FormatException {
    return null;
  }
}

bool isCanonicalBase64Url(String raw, int expectedLength) {
  final bytes = tryDecodeBase64UrlFixedLength(raw, expectedLength);
  return bytes != null && encodeBase64UrlNoPad(bytes) == raw;
}
