import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Future<String> sha256OfBytes(Uint8List bytes) =>
    Isolate.run(() => sha256.convert(bytes).toString());

Future<String> sha256OfFile(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).single).toString(),
);
