import 'dart:typed_data';

abstract interface class Sha256Digest() {
  Future<Uint8List> hash(Uint8List bytes);
}
