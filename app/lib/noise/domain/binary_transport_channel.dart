import 'dart:typed_data';

abstract interface class BinaryTransportChannel() {
  int? get closeCode;

  Future<Uint8List?> receiveBytes();

  Future<void> sendBytes(Uint8List payload);

  void checkConnectionEvery(Duration interval);

  void checkConnectionNow(Duration patience);

  Future<void> close();
}
