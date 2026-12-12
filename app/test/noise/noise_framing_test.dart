import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _sequentialBytes(int length) {
  return Uint8List.fromList(List<int>.generate(length, (i) => i & 0xff));
}

void main() {
  group('Noise framing and chunking', () {
    for (final testCase in [
      (size: 0, expectedChunks: 1, label: 'empty payload'),
      (size: 1, expectedChunks: 1, label: 'single byte payload'),
      (
        size: noiseMaxChunkPayloadBytes,
        expectedChunks: 1,
        label: 'exact single-chunk boundary (65518 bytes)',
      ),
      (
        size: noiseMaxChunkPayloadBytes + 1,
        expectedChunks: 2,
        label: 'one byte past single-chunk boundary (65519 bytes)',
      ),
      (
        size: noiseMaxChunkPayloadBytes * 3 + 77,
        expectedChunks: 4,
        label: 'multi-chunk payload',
      ),
    ]) {
      test('should encode and reassemble ${testCase.label}', () {
        final payload = _sequentialBytes(testCase.size);

        final frames = encodeChunks(payload);
        expect(frames, hasLength(testCase.expectedChunks));
        for (final frame in frames) {
          expect(frame.length, lessThanOrEqualTo(noiseMaxPlaintextBytes));
        }

        final reassembler = FrameReassembler();
        for (final continuation in frames.sublist(0, frames.length - 1)) {
          expect(reassembler.feed(continuation), isNull);
          expect(reassembler.hasPending, isTrue);
        }

        final assembled = reassembler.feed(frames.last);
        expect(assembled, equals(payload));
        expect(reassembler.hasPending, isFalse);
      });
    }

    test('should reject empty plaintext frame', () {
      final reassembler = FrameReassembler();

      expect(
        () => reassembler.feed(Uint8List(0)),
        throwsA(isA<InvalidFrameException>()),
      );
      expect(reassembler.hasPending, isFalse);
    });

    test('should reject unknown chunk flag byte', () {
      final reassembler = FrameReassembler();

      expect(
        () => reassembler.feed(Uint8List.fromList(const [0x02, 0x41, 0x42])),
        throwsA(isA<InvalidFrameException>()),
      );
      expect(reassembler.hasPending, isFalse);
    });

    test('should reject empty continuation chunk', () {
      final reassembler = FrameReassembler();

      expect(
        () => reassembler.feed(Uint8List.fromList(const [frameFlagMore])),
        throwsA(isA<InvalidFrameException>()),
      );
      expect(reassembler.hasPending, isFalse);
    });

    test('should reject oversized message when encoding', () {
      final config = FramingConfig(
        maxChunkPayloadBytes: 16,
        maxMessageBytes: 32,
      );

      expect(
        () => encodeChunks(Uint8List(33), config: config),
        throwsA(isA<MessageTooLargeException>()),
      );
    });

    test('should reject oversized message when reassembling', () {
      final config = FramingConfig(
        maxChunkPayloadBytes: 16,
        maxMessageBytes: 32,
      );
      final reassembler = FrameReassembler(config: config);
      final chunkA = Uint8List.fromList([frameFlagMore, ...Uint8List(16)]);
      final chunkB = Uint8List.fromList([frameFlagMore, ...Uint8List(16)]);
      final chunkC = Uint8List.fromList([frameFlagFinal, 0x01]);

      expect(reassembler.feed(chunkA), isNull);
      expect(reassembler.feed(chunkB), isNull);
      expect(
        () => reassembler.feed(chunkC),
        throwsA(isA<MessageTooLargeException>()),
      );
      expect(reassembler.hasPending, isFalse);
    });
  });
}
