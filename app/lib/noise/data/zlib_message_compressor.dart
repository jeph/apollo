import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/noise/domain/message_compressor.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';

final class ZlibMessageCompressor implements MessageCompressor {
  const new();

  @override
  Future<Uint8List> compress(Uint8List message) async =>
      message.length > noiseMaxChunkPayloadBytes
      ? await Isolate.run(() => _deflate(message))
      : _deflate(message);

  @override
  Uint8List decompress(Uint8List compressed, {required int maxBytes}) {
    final message = BytesBuilder(copy: false);
    try {
      for (final part in _run(
        RawZLibFilter.inflateFilter(raw: true),
        compressed,
      )) {
        if (message.length + part.length > maxBytes) {
          throw MessageTooLargeException(
            'decompressed message exceeds maximum $maxBytes bytes',
          );
        }
        message.add(part);
      }
    } on FormatException {
      throw const InvalidFrameException('compressed message is corrupt');
    }
    return message.takeBytes();
  }
}

Uint8List _deflate(Uint8List message) {
  final compressed = BytesBuilder(copy: false);
  _run(RawZLibFilter.deflateFilter(raw: true), message).forEach(compressed.add);
  return compressed.takeBytes();
}

Iterable<List<int>> _run(RawZLibFilter filter, Uint8List input) sync* {
  filter.process(input, 0, input.length);
  yield* _drain(() => filter.processed(flush: false));
  yield* _drain(() => filter.processed(end: true));
}

Iterable<List<int>> _drain(List<int>? Function() next) sync* {
  for (var part = next(); part != null; part = next()) {
    yield part;
  }
}
