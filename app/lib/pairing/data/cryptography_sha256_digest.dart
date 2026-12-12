import 'dart:typed_data';

import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:cryptography/cryptography.dart';

final class CryptographySha256Digest implements Sha256Digest {
  new({Sha256? algorithm}) : _algorithm = algorithm ?? Sha256();

  final Sha256 _algorithm;

  @override
  Future<Uint8List> hash(Uint8List bytes) async {
    final hash = await _algorithm.hash(bytes);
    return Uint8List.fromList(hash.bytes);
  }
}
