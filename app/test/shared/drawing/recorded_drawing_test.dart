import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kotlin's `RecordingTest` writes this file, and fails if it is outdated.
List<List<String>> _recorded() => [
  for (final line in File(
    'test/shared/drawing/recorded_drawing.txt',
  ).readAsLinesSync())
    line.split(' ').skip(1).toList(),
];

String _kotlinName(Enum value) => value.name
    .replaceAllMapped(RegExp('[A-Z]'), (match) => '_${match[0]}')
    .toUpperCase();

Future<String Function(int x, int y)> _play(
  DrawingPlayer player,
  List<String> steps,
) async {
  final recorder = PictureRecorder();
  player.play(
    Float32List.fromList([for (final step in steps) double.parse(step)]),
    Canvas(recorder),
  );
  final image = await recorder.endRecording().toImage(110, 10);
  final bytes = (await image.toByteData())!;
  String colorAt(int x, int y) =>
      bytes.getUint32(4 * (110 * y + x)).toRadixString(16).padLeft(8, '0');
  return colorAt;
}

void main() {
  const clear = '00000000';
  const red = 'ff0000ff';
  const green = '00ff00ff';
  const blue = '0000ffff';

  group('Recorded drawing', () {
    test('should have the same steps in Kotlin and Dart', () {
      final [steps, parts, ...] = _recorded();

      expect(steps, DrawingStep.values.map(_kotlinName));
      expect(parts, PathPart.values.map(_kotlinName));
    });

    test('should look the same in each of its frames', () async {
      final [_, _, ...frames] = _recorded();
      final player = DrawingPlayer(shaders: (_) => throw UnimplementedError());
      addTearDown(player.dispose);

      expect(frames, hasLength(2));
      for (final frame in frames) {
        final colorAt = await _play(player, frame);

        expect(
          {
            'rectangle': [colorAt(0, 0), colorAt(9, 9)],
            'circle': [colorAt(25, 5), colorAt(20, 0)],
            'shape': [colorAt(45, 5), colorAt(41, 5)],
            'spread shape': [colorAt(55, 5), colorAt(51, 5), colorAt(50, 5)],
            'leaf below its edge': colorAt(65, 8),
            'icon': [colorAt(75, 5), colorAt(78, 1)],
            'turned': [colorAt(85, 8), colorAt(85, 1), colorAt(81, 8)],
            'rounded rectangle': [colorAt(95, 5), colorAt(90, 0)],
            'line': [colorAt(105, 5), colorAt(101, 1)],
          },
          {
            'rectangle': [red, red],
            'circle': [blue, clear],
            'shape': [green, clear],
            'spread shape': [red, red, clear],
            'leaf below its edge': clear,
            'icon': [blue, clear],
            'turned': [green, clear, clear],
            'rounded rectangle': [red, clear],
            'line': [blue, clear],
          },
        );
        // Halfway out it is half as bright and half as opaque, but not darker.
        final glow = int.parse(colorAt(32, 5), radix: 16);
        expect(glow & 0xFF, inInclusiveRange(0x60, 0xA0));
        expect(glow >> 16, closeTo(glow & 0xFF, 2));
        expect(_reds(colorAt, [10, 15, 19]), [
          greaterThan(0xE0),
          inInclusiveRange(0x60, 0x90),
          lessThan(0x20),
        ]);
      }
    });
  });
}

List<int> _reds(String Function(int x, int y) colorAt, List<int> places) => [
  for (final x in places) int.parse(colorAt(x, 5).substring(0, 2), radix: 16),
];
