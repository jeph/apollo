import 'dart:typed_data';

abstract interface class MessageCompressor {
  Future<Uint8List> compress(Uint8List message);

  Uint8List decompress(Uint8List compressed, {required int maxBytes});
}
