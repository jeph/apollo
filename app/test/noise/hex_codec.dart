import 'dart:typed_data';

Uint8List hexToBytes(String hex) {
  final output = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < output.length; i++) {
    output[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return output;
}

String bytesToHex(Uint8List bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}
