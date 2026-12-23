import 'dart:typed_data';

import 'package:apollo/noise/domain/message_compressor.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:meta/meta.dart';

@immutable
final class FramingConfig {
  new({
    this.maxChunkPayloadBytes = noiseMaxChunkPayloadBytes,
    this.maxMessageBytes = defaultMaxMessageBytes,
  }) {
    if (maxChunkPayloadBytes < 1 ||
        maxChunkPayloadBytes > noiseMaxChunkPayloadBytes) {
      throw ArgumentError.value(
        maxChunkPayloadBytes,
        'maxChunkPayloadBytes',
        'must be between 1 and $noiseMaxChunkPayloadBytes',
      );
    }
    if (maxMessageBytes < maxChunkPayloadBytes) {
      throw ArgumentError.value(
        maxMessageBytes,
        'maxMessageBytes',
        'must be >= maxChunkPayloadBytes',
      );
    }
  }

  final int maxChunkPayloadBytes;
  final int maxMessageBytes;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is FramingConfig &&
            other.maxChunkPayloadBytes == maxChunkPayloadBytes &&
            other.maxMessageBytes == maxMessageBytes);
  }

  @override
  int get hashCode => Object.hash(maxChunkPayloadBytes, maxMessageBytes);
}

final defaultFramingConfig = FramingConfig();

Future<List<Uint8List>> encodeMessage(
  Uint8List payload, {
  required MessageCompressor compressor,
  FramingConfig? config,
}) async {
  final effectiveConfig = config ?? defaultFramingConfig;
  if (payload.length < noiseMinCompressibleBytes ||
      payload.length > effectiveConfig.maxMessageBytes) {
    return encodeChunks(payload, config: effectiveConfig);
  }
  final compressed = await compressor.compress(payload);
  if (compressed.length >= payload.length) {
    return encodeChunks(payload, config: effectiveConfig);
  }
  return encodeChunks(
    compressed,
    config: effectiveConfig,
    finalFlag: frameFlagFinalCompressed,
  );
}

List<Uint8List> encodeChunks(
  Uint8List payload, {
  FramingConfig? config,
  int finalFlag = frameFlagFinal,
}) {
  final effectiveConfig = config ?? defaultFramingConfig;
  if (payload.length > effectiveConfig.maxMessageBytes) {
    throw MessageTooLargeException(
      'message size ${payload.length} exceeds maximum '
      '${effectiveConfig.maxMessageBytes} bytes',
    );
  }

  if (payload.isEmpty) {
    return [
      Uint8List.fromList([finalFlag]),
    ];
  }

  final chunkSize = effectiveConfig.maxChunkPayloadBytes;
  final totalLength = payload.length;
  final frames = <Uint8List>[];

  for (var offset = 0; offset < totalLength; offset += chunkSize) {
    final end = offset + chunkSize < totalLength
        ? offset + chunkSize
        : totalLength;
    final flag = end < totalLength ? frameFlagMore : finalFlag;
    final sliceLength = end - offset;
    final frame = Uint8List(frameHeaderBytes + sliceLength);
    frame[0] = flag;
    frame.setRange(frameHeaderBytes, frame.length, payload, offset);
    frames.add(frame);
  }

  return frames;
}

final class FrameReassembler {
  new({required this._compressor, FramingConfig? config})
    : _config = config ?? defaultFramingConfig;

  final MessageCompressor _compressor;
  final FramingConfig _config;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  bool _hasPending = false;

  bool get hasPending => _hasPending;

  void reset() {
    _buffer.clear();
    _hasPending = false;
  }

  Uint8List? feed(Uint8List frame) {
    if (frame.isEmpty) {
      _fail(
        const InvalidFrameException('received empty framed Noise plaintext'),
      );
    }

    final flag = frame[0];
    if (flag != frameFlagFinal &&
        flag != frameFlagMore &&
        flag != frameFlagFinalCompressed) {
      _fail(
        InvalidFrameException(
          'unsupported chunk frame flag: 0x${flag.toRadixString(16)}',
        ),
      );
    }

    final chunkLength = frame.length - frameHeaderBytes;
    if (chunkLength > _config.maxChunkPayloadBytes) {
      _fail(
        InvalidFrameException(
          'chunk payload size $chunkLength exceeds maximum '
          '${_config.maxChunkPayloadBytes} bytes',
        ),
      );
    }

    if (flag == frameFlagMore && chunkLength == 0) {
      _fail(
        const InvalidFrameException('continuation chunk must not be empty'),
      );
    }

    final nextSize = _buffer.length + chunkLength;
    if (nextSize > _config.maxMessageBytes) {
      _fail(
        MessageTooLargeException(
          'reassembled message size $nextSize exceeds maximum '
          '${_config.maxMessageBytes} bytes',
        ),
      );
    }

    if (chunkLength > 0) {
      _buffer.add(Uint8List.sublistView(frame, frameHeaderBytes));
    }
    _hasPending = true;

    if (flag == frameFlagMore) {
      return null;
    }

    final assembled = _buffer.takeBytes();
    _hasPending = false;
    if (flag == frameFlagFinal) return assembled;
    return _compressor.decompress(assembled, maxBytes: _config.maxMessageBytes);
  }

  Never _fail(NoiseSessionException exception) {
    reset();
    throw exception;
  }
}
