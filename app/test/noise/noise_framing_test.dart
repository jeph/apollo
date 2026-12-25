import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:apollo/noise/data/zlib_message_compressor.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_framing.dart';
import 'package:apollo/rpc/data/noise_gateway_connector.dart';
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

FrameReassembler _reassembler({FramingConfig config = defaultFramingConfig}) =>
    FrameReassembler(compressor: rpcMessageCompressor(), config: config);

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
      const config = FramingConfig(
        maxChunkPayloadBytes: 16,
        maxMessageBytes: 32,
      );

      expect(
        () => encodeChunks(Uint8List(33), config: config),
        throwsA(isA<MessageTooLargeException>()),
      );
    });

    test('should reject oversized message when reassembling', () {
      const config = FramingConfig(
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
    final compressor = rpcMessageCompressor();

    test('should shrink repetitive text and restore it exactly', () async {
      final message = utf8.encode('🚀 chat history — 日本語 & café\n' * 9000);

      final frames = encodeMessage(message, compressor: compressor);

      expect(message.length, greaterThan(noiseMaxChunkPayloadBytes * 5));
      expect(frames, hasLength(1));
      expect(frames.single.first, frameFlagFinalCompressed);
      expect(_reassembler().feed(frames.single), message);
    });

    test('should restore compressed messages split across frames', () async {
      final message = utf8.encode(base64Encode(_randomBytes(200000)));

      final frames = encodeMessage(message, compressor: compressor);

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

    test('should send messages unchanged when compression cannot help', () {
      for (final message in [
        Uint8List(0),
        utf8.encode('{'),
        _randomBytes(4096),
      ]) {
        expect(
          encodeMessage(message, compressor: compressor),
          encodeChunks(message),
        );
      }
    });

    test('should shrink a short update to about half its size', () {
      final update = utf8.encode(
        '{"jsonrpc":"2.0","method":"visibility","params":'
        '{"conversation_id":"20260311_142530_a1b2c3d4","previews":'
        '["20260311_142530_a1b2c3d4"]}}',
      );

      final frame = encodeMessage(update, compressor: compressor).single;

      expect(frame.length, lessThan(update.length * 0.6));
      expect(_reassembler().feed(frame), update);
    });

    test('should accept a message that expands to the exact limit', () async {
      const config = FramingConfig(
        maxChunkPayloadBytes: 1024,
        maxMessageBytes: 100000,
      );
      final message = Uint8List(100000);

      final frames = encodeMessage(
        message,
        compressor: compressor,
        config: config,
      );

      expect(_reassembler(config: config).feed(frames.single), message);
    });

    test('should reject a message that expands past the limit', () async {
      final bomb = compressor.compress(Uint8List(100001));
      final reassembler = _reassembler(
        config: const FramingConfig(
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

    final intact = rpcMessageCompressor().compress(
      utf8.encode('history ' * 1000),
    );
    final otherDictionary = ZlibMessageCompressor(
      dictionary: utf8.encode('another dictionary'),
    );
    for (final (damage, compressed) in [
      ('corrupt', [0xff, 0xff]),
      (
        'given the wrong checksum',
        [...intact.take(intact.length - 1), intact.last ^ 1],
      ),
      (
        'compressed with another dictionary',
        otherDictionary.compress(utf8.encode('history ' * 1000)),
      ),
    ]) {
      test('should reject a compressed message that is $damage', () {
        expect(
          () => _reassembler().feed(
            Uint8List.fromList([frameFlagFinalCompressed, ...compressed]),
          ),
          throwsA(isA<InvalidFrameException>()),
        );
      });
    }
  });
}
