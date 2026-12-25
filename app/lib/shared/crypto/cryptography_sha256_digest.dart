import 'dart:typed_data';

import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:cryptography/cryptography.dart';

final class CryptographySha256Digest() implements Sha256Digest {
  final _algorithm = Sha256();

  @override
  Future<Uint8List> hash(Uint8List bytes) async {
    final hash = await _algorithm.hash(bytes);
    return Uint8List.fromList(hash.bytes);
  }
}
