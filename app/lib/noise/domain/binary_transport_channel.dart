import 'dart:typed_data';

abstract interface class BinaryTransportChannel {
  Future<Uint8List?> receiveBytes();

  Future<void> sendBytes(Uint8List payload);

  Future<void> close();
}
