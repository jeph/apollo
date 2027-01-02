import 'dart:typed_data';
import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';
import 'package:flutter_test/flutter_test.dart';

const _red = 0xFFFF0000;
const _green = 0xFF00FF00;
const _blue = 0xFF0000FF;

/// A step with its numbers, as Kotlin writes them.
List<num> _step(DrawingStep step, [List<num> numbers = const []]) => [
  step.index,
  ...numbers,
];

List<num> _color(int argb) => [argb >> 16, argb & 0xFFFF];

List<num> _plain(int argb) => [0, ..._color(argb)];

List<num> _square(int number) {
  final parts = <num>[
    PathPart.move.index, 2, 2, //
    PathPart.line.index, 8, 2,
    PathPart.line.index, 8, 8,
    PathPart.line.index, 2, 8,
    PathPart.close.index,
  ];
  return _step(.makePath, [number, parts.length, ...parts]);
}

/// Of Pip's values, only `side`, `bodyRatio`, `light` and `bodySize`.
List<num> _pip({required double side}) => [
  for (var i = 0; i < 48; i++)
    switch (i) {
      0 => side,
      1 || 5 || 33 => 1,
      _ => 0,
    },
];

/// Turns every pixel into one colour.
List<num> _only(int red, int green, int blue) => [
  for (final offset in [red, green, blue, 255]) ...[0, 0, 0, 0, offset],
];

Float32List _frame(List<List<num>> steps) => Float32List.fromList([
  for (final step in steps)
    for (final number in step) number.toDouble(),
]);

/// The colours at some places of a picture with 10 by 10 pixels.
Future<List<String>> _play(
  DrawingPlayer player,
  List<List<num>> steps,
  List<(int, int)> places,
) async {
  final recorder = PictureRecorder();
  player.play(_frame(steps), Canvas(recorder));
  final image = await recorder.endRecording().toImage(10, 10);
  final bytes = (await image.toByteData())!;
  return [
    for (final (x, y) in places)
      bytes.getUint32(4 * (10 * y + x)).toRadixString(16).padLeft(8, '0'),
  ];
}

void main() {
  const clear = '00000000';
  const red = 'ff0000ff';
  const green = '00ff00ff';
  const blue = '0000ffff';
  late FragmentProgram pipBack;
  late DrawingPlayer player;

  setUpAll(() async {
    pipBack = await FragmentProgram.fromAsset('shaders/pip/pip_back.frag');
  });

  setUp(() {
    final shader = pipBack.fragmentShader();
    player = DrawingPlayer(shaders: (_) => shader);
    addTearDown(player.dispose);
  });

  group('Drawing player', () {
    test('should draw rectangles and circles in their colours', () async {
      expect(
        await _play(
          player,
          [
            _step(.rectangle, [0, 0, 10, 5, ..._plain(_red)]),
            _step(.translate, [5, 8]),
            _step(.circle, [1.9, ..._plain(_blue)]),
          ],
          [(1, 1), (5, 8), (1, 8)],
        ),
        [red, blue, clear],
      );
    });

    test('should move, scale and turn until it restores', () async {
      expect(
        await _play(
          player,
          [
            _step(.save),
            _step(.translate, [5, 5]),
            _step(.rotate, [90]),
            _step(.scale, [2, 1]),
            // Goes down instead of right, for twice as long.
            _step(.rectangle, [0, -1, 2, 1, ..._plain(_red)]),
            _step(.restore),
            _step(.rectangle, [0, 0, 2, 2, ..._plain(_green)]),
          ],
          [(5, 8), (8, 5), (1, 1)],
        ),
        [red, clear, green],
      );
    });

    test('should keep a path for later frames until it is forgotten', () async {
      await _play(player, [_square(3)], []);
      final steps = [
        _step(.path, [3, 0, ..._plain(_red)]),
      ];

      expect(await _play(player, steps, [(5, 5), (1, 1)]), [red, clear]);

      await _play(player, [
        _step(.forget, [3]),
      ], []);
      await expectLater(_play(player, steps, []), throwsA(isA<TypeError>()));
    });

    test('should grow a path by half of the line along its edge', () async {
      expect(
        await _play(
          player,
          [
            _square(0),
            _step(.path, [0, 2, ..._plain(_red)]),
          ],
          [(5, 1), (5, 5), (5, 0)],
        ),
        [red, red, clear],
      );
    });

    test('should draw only the line of a path', () async {
      expect(
        await _play(
          player,
          [
            _square(0),
            _step(.line, [0, 2, ..._plain(_red)]),
          ],
          [(5, 1), (5, 2), (5, 5)],
        ),
        [red, red, clear],
      );
    });

    test('should round the corners of a rectangle', () async {
      expect(
        await _play(
          player,
          [
            _step(.roundedRectangle, [0, 0, 10, 10, 5, ..._color(_green)]),
          ],
          [(5, 5), (1, 5), (0, 0)],
        ),
        [green, green, clear],
      );
    });

    test('should write words until they are forgotten', () async {
      // Every letter of the font in tests is a square.
      DrawnWords words(int number, String text, int color) => DrawnWords(
        Float32List.fromList([
          for (final value in [number, 4, ..._color(color), 9])
            value.toDouble(),
        ]),
        text,
      );

      expect(player.measure(words(7, 'a', _red)), const Size(4, 4));
      expect(player.measure(words(8, 'bb cc', _blue)), const Size(9, 8));
      expect(
        await _play(
          player,
          [
            _step(.words, [7]),
            _step(.forget, [7]),
            _step(.translate, [0, 4]),
            _step(.words, [8]),
          ],
          [(1, 1), (5, 1), (6, 5), (9, 5)],
        ),
        [red, clear, blue, clear],
      );
      await expectLater(
        _play(player, [
          _step(.words, [7]),
        ], []),
        throwsA(isA<TypeError>()),
      );
    });

    test('should fill with gradients', () async {
      final colors = await _play(
        player,
        [
          _step(.makeLinear, [
            0,
            0,
            0,
            10,
            0,
            ..._color(_red),
            ..._color(_blue),
          ]),
          _step(.makeRadial, [1, 5, ..._color(_green), ..._color(_blue)]),
          _step(.rectangle, [0, 0, 10, 5, 1, 0]),
          _step(.translate, [5, 10]),
          _step(.circle, [5, 1, 1]),
        ],
        [(0, 0), (9, 0), (5, 9)],
      );

      final [left, right, middle] = [
        for (final color in colors) int.parse(color, radix: 16),
      ];
      expect(left >> 24, greaterThan(0xE0));
      expect((right >> 8) & 0xFF, greaterThan(0xE0));
      expect((middle >> 16) & 0xFF, greaterThan(0xA0));
    });

    test('should draw a shader with the values of each step', () async {
      final small = await _play(
        player,
        [
          _step(.shade, [0, 0, 10, 10, 0, 48, ..._pip(side: 4)]),
        ],
        [(2, 2), (9, 9)],
      );
      final both = await _play(
        player,
        [
          _step(.shade, [0, 0, 10, 10, 0, 48, ..._pip(side: 4)]),
          _step(.shade, [9, 9, 10, 10, 0, 48, ..._pip(side: 10)]),
        ],
        [(2, 2)],
      );

      expect(small.first, isNot(clear));
      expect(both, [small.first]);
    });

    test('should show a kept picture again without its values', () async {
      final drawn = await _play(
        player,
        [
          _step(.shade, [2, 2, 10, 10, 0, 48, ..._pip(side: 10)]),
        ],
        [(6, 6), (1, 1)],
      );
      final first = await _play(
        player,
        [
          _step(.redraw, [0, 0, 10, 10, 0, 48, ..._pip(side: 10)]),
          _step(.picture, [0, 0]),
        ],
        [(6, 6)],
      );
      final second = await _play(
        player,
        [
          _step(.picture, [0, 0]),
        ],
        [(6, 6)],
      );

      expect(drawn, [isNot(clear), clear]);
      expect(first, [drawn.first]);
      expect(second, first);
    });

    test('should place a kept picture', () async {
      expect(
        await _play(
          player,
          [
            _step(.redraw, [0, 0, 4, 4, 0, 48, ..._pip(side: 4)]),
            _step(.translate, [6, 6]),
            _step(.picture, [0, 1, ..._only(0, 255, 0)]),
          ],
          [(7, 7), (5, 5)],
        ),
        [green, clear],
      );
    });

    test('should darken what is below a picture that asks for it', () async {
      expect(
        await _play(
          player,
          [
            _step(.redraw, [0, 1, 4, 4, 0, 48, ..._pip(side: 4)]),
            _step(.rectangle, [0, 0, 10, 10, ..._plain(_red)]),
            _step(.picture, [0, 1, ..._only(0, 255, 0)]),
          ],
          [(1, 1), (8, 8)],
        ),
        ['000000ff', red],
      );
    });
  });
}
