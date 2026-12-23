import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:apollo/noise/data/zlib_message_compressor.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _sequentialBytes(int length) {
  return Uint8List.fromList(List<int>.generate(length, (i) => i & 0xff));
}

Uint8List _randomBytes(int length) {
  final random = Random(7);
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

FrameReassembler _reassembler({FramingConfig? config}) =>
    FrameReassembler(compressor: const ZlibMessageCompressor(), config: config);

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

        final reassembler = _reassembler();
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
      final reassembler = _reassembler();

      expect(
        () => reassembler.feed(Uint8List(0)),
        throwsA(isA<InvalidFrameException>()),
      );
      expect(reassembler.hasPending, isFalse);
    });

    test('should reject unknown chunk flag byte', () {
      final reassembler = _reassembler();

      expect(
        () => reassembler.feed(Uint8List.fromList(const [0x03, 0x41, 0x42])),
        throwsA(isA<InvalidFrameException>()),
      );
      expect(reassembler.hasPending, isFalse);
    });

    test('should reject empty continuation chunk', () {
      final reassembler = _reassembler();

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
      final reassembler = _reassembler(config: config);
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

  group('Message compression', () {
    const compressor = ZlibMessageCompressor();

    test('should shrink repetitive text and restore it exactly', () async {
      final message = utf8.encode('🚀 chat history — 日本語 & café\n' * 9000);

      final frames = await encodeMessage(message, compressor: compressor);

      expect(message.length, greaterThan(noiseMaxChunkPayloadBytes * 5));
      expect(frames, hasLength(1));
      expect(frames.single.first, frameFlagFinalCompressed);
      expect(_reassembler().feed(frames.single), message);
    });

    test('should restore compressed messages split across frames', () async {
      final message = utf8.encode(base64Encode(_randomBytes(200000)));

      final frames = await encodeMessage(message, compressor: compressor);

      final reassembler = _reassembler();
      expect(frames.map((frame) => frame.first), [
        frameFlagMore,
        frameFlagMore,
        frameFlagMore,
        frameFlagFinalCompressed,
      ]);
      expect(frames.take(3).map(reassembler.feed), [null, null, null]);
      expect(reassembler.feed(frames.last), message);
    });

    test('should send short and incompressible messages unchanged', () async {
      final short = utf8.encode('a' * (noiseMinCompressibleBytes - 1));
      final random = _randomBytes(4096);

      expect(
        await encodeMessage(short, compressor: compressor),
        encodeChunks(short),
      );
      expect(
        await encodeMessage(random, compressor: compressor),
        encodeChunks(random),
      );
    });

    test('should accept a message that expands to the exact limit', () async {
      final config = FramingConfig(
        maxChunkPayloadBytes: 1024,
        maxMessageBytes: 100000,
      );
      final message = Uint8List(100000);

      final frames = await encodeMessage(
        message,
        compressor: compressor,
        config: config,
      );

      expect(_reassembler(config: config).feed(frames.single), message);
    });

    test('should reject a message that expands past the limit', () async {
      final bomb = await compressor.compress(Uint8List(100001));
      final reassembler = _reassembler(
        config: FramingConfig(
          maxChunkPayloadBytes: 1024,
          maxMessageBytes: 100000,
        ),
      );

      expect(
        () => reassembler.feed(
          Uint8List.fromList([frameFlagFinalCompressed, ...bomb]),
        ),
        throwsA(isA<MessageTooLargeException>()),
      );
      expect(reassembler.hasPending, isFalse);
    });

    test('should reject corrupt compressed messages', () {
      expect(
        () => _reassembler().feed(
          Uint8List.fromList(const [frameFlagFinalCompressed, 0xff, 0xff]),
        ),
        throwsA(isA<InvalidFrameException>()),
      );
    });
  });
}
