import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' hide TextStyle;

import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/shared/text_direction.dart';
import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle;

/// The steps of a drawing. In a frame, each is its place in this list, followed
/// by its numbers. Kotlin writes the same ones.
enum DrawingStep {
  /// Number of the path, how many numbers follow, and for each part its place
  /// in [PathPart] with its points.
  makePath,

  /// Number of the gradient, from x and y, to x and y, and both colours.
  makeLinear,

  /// Number of the gradient, its radius around 0, and the inner and the outer
  /// colour.
  makeRadial,

  /// Number of a path, a gradient, a text or a picture that isn't used any
  /// more.
  forget,

  save,
  restore,

  /// By x and y.
  translate,
  scale,

  /// In degrees.
  rotate,

  /// Left, top, right, bottom, number of the shader, and how many values follow
  /// for it. The edges aren't smoothed.
  shade,

  /// Left, top, right, bottom and an ink, which is either 0 and a colour, or 1
  /// and the number of a gradient. A colour is its alpha and red, and its green
  /// and blue, because a float can't hold all four exactly.
  rectangle,

  /// Left, top, right, bottom, the radius of its corners, and a colour.
  roundedRectangle,

  /// The radius around 0 and an ink.
  circle,

  /// Number of the path, the width of a round line along its edge, and an ink.
  /// Half of that line is outside the path. Only an opaque ink may have one.
  path,

  /// Number of the path, the width of the line and an ink. The ends are round.
  line,

  /// Number of the [DrawnWords], whose top left corner is at 0.
  words,

  /// Number of the picture, 0 to cover what is below it or 1 to multiply the
  /// colours, its width and height, and its shader with the values, as [shade]
  /// has them.
  redraw,

  /// Number of the picture, whose corner is at 0, and either 0, or 1 and the 20
  /// numbers of a [ColorFilter.matrix].
  picture,
}

enum PathPart { move, line, quadratic, conic, close }

/// A text in a drawing. Kotlin has its number, the size of its font, its colour
/// and how wide it may get.
final class DrawnWords._(
  final int number,
  final double fontSize,
  final Color color,
  final double room,
  final String text,
) {
  factory(Float32List look, String text) {
    final numbers = _Numbers(look);
    return ._(
      numbers.whole(),
      numbers.next(),
      numbers.color(),
      numbers.next(),
      text,
    );
  }
}

/// Draws what the shared Kotlin writes down. It knows the steps, but not what
/// they show. Paths, gradients, texts and pictures stay until they are
/// forgotten, so every frame has to be played once, in order.
final class DrawingPlayer {
  /// The given function returns a shader by its number.
  new({required this._shaders});

  final FragmentShader Function(int number) _shaders;
  final _paths = <int, Path>{};
  final _gradients = <int, Gradient>{};
  final _words = <int, TextPainter>{};
  final _pictures = <int, _KeptPicture>{};
  final _smooth = Paint();

  /// With smoothed edges, Impeller moves a shader to the next whole pixel.
  final _sharp = Paint()..isAntiAlias = false;
  final _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Lays out [words] for the next frames, and returns their size.
  Size measure(DrawnWords words) {
    final painter = TextPainter(
      text: TextSpan(
        text: words.text,
        style: TextStyle(
          fontFamily: apolloSansFontFamily,
          fontWeight: .w600,
          fontSize: words.fontSize,
          color: words.color,
        ),
      ),
      textDirection: textDirectionOf(words.text),
    )..layout(maxWidth: words.room);
    _words[words.number] = painter;
    return painter.size;
  }

  void play(Float32List frame, Canvas canvas) {
    final numbers = _Numbers(frame);
    while (numbers.hasMore) {
      _playStep(DrawingStep.values[numbers.whole()], numbers, canvas);
    }
  }

  void dispose() {
    for (final picture in _pictures.values) {
      picture.image?.dispose();
    }
    _pictures.clear();
    for (final words in _words.values) {
      words.dispose();
    }
    _words.clear();
  }

  void _playStep(DrawingStep step, _Numbers numbers, Canvas canvas) {
    switch (step) {
      case .makePath:
        _paths[numbers.whole()] = _readPath(numbers);
      case .makeLinear:
        _gradients[numbers.whole()] = Gradient.linear(
          numbers.point(),
          numbers.point(),
          _blend(numbers.color(), numbers.color()),
        );
      case .makeRadial:
        _gradients[numbers.whole()] = Gradient.radial(
          Offset.zero,
          numbers.next(),
          _blend(numbers.color(), numbers.color()),
        );
      case .forget:
        _forget(numbers.whole());
      case .save:
        canvas.save();
      case .restore:
        canvas.restore();
      case .translate:
        canvas.translate(numbers.next(), numbers.next());
      case .scale:
        canvas.scale(numbers.next(), numbers.next());
      case .rotate:
        canvas.rotate(numbers.next() * math.pi / 180);
      case .shade:
        canvas.drawRect(numbers.rect(), _readShader(numbers));
      case .rectangle:
        canvas.drawRect(numbers.rect(), _readInk(numbers, _smooth));
      case .roundedRectangle:
        canvas.drawRRect(
          .fromRectAndRadius(numbers.rect(), .circular(numbers.next())),
          _smooth
            ..shader = null
            ..color = numbers.color(),
        );
      case .circle:
        canvas.drawCircle(
          Offset.zero,
          numbers.next(),
          _readInk(numbers, _smooth),
        );
      case .path:
        final path = _paths[numbers.whole()]!;
        final spread = numbers.next();
        canvas.drawPath(path, _readInk(numbers, _smooth));
        if (spread > 0) canvas.drawPath(path, _lineLike(_smooth, spread));
      case .line:
        final path = _paths[numbers.whole()]!;
        _line.strokeWidth = numbers.next();
        canvas.drawPath(path, _readInk(numbers, _line));
      case .words:
        _words[numbers.whole()]!.paint(canvas, .zero);
      case .redraw:
        _redraw(
          _pictures.putIfAbsent(numbers.whole(), _KeptPicture.new),
          numbers,
        );
      case .picture:
        _show(_pictures[numbers.whole()]!, numbers, canvas);
    }
  }

  void _forget(int number) {
    _paths.remove(number);
    _gradients.remove(number);
    _words.remove(number)?.dispose();
    _pictures.remove(number)?.image?.dispose();
  }

  Path _readPath(_Numbers numbers) {
    final path = Path();
    final end = numbers.whole() + numbers.at;
    while (numbers.at < end) {
      switch (PathPart.values[numbers.whole()]) {
        case .move:
          path.moveTo(numbers.next(), numbers.next());
        case .line:
          path.lineTo(numbers.next(), numbers.next());
        case .quadratic:
          path.quadraticBezierTo(
            numbers.next(),
            numbers.next(),
            numbers.next(),
            numbers.next(),
          );
        case .conic:
          path.conicTo(
            numbers.next(),
            numbers.next(),
            numbers.next(),
            numbers.next(),
            numbers.next(),
          );
        case .close:
          path.close();
      }
    }
    return path;
  }

  Paint _readInk(_Numbers numbers, Paint paint) => numbers.flag()
      ? (paint
          ..shader = _gradients[numbers.whole()]
          ..color = const Color(0xFF000000))
      : (paint
          ..shader = null
          ..color = numbers.color());

  Paint _lineLike(Paint ink, double width) => _line
    ..shader = ink.shader
    ..color = ink.color
    ..strokeWidth = width;

  Paint _readShader(_Numbers numbers) {
    final shader = _shaders(numbers.whole());
    final count = numbers.whole();
    for (var i = 0; i < count; i++) {
      shader.setFloat(i, numbers.next());
    }
    return _sharp..shader = shader;
  }

  void _redraw(_KeptPicture kept, _Numbers numbers) {
    kept.darkens = numbers.flag();
    final width = numbers.next();
    final height = numbers.next();
    final paint = _readShader(numbers);
    kept.image?.dispose();
    kept.image = _paint(
      width.toInt(),
      height.toInt(),
      (canvas) => canvas.drawRect(.fromLTWH(0, 0, width, height), paint),
    );
  }

  void _show(_KeptPicture kept, _Numbers numbers, Canvas canvas) {
    final image = kept.image!;
    final paint = Paint()..filterQuality = .low;
    final isRecolored = numbers.flag();
    if (isRecolored) paint.colorFilter = .matrix(numbers.list(20));
    if (!kept.darkens) return canvas.drawImage(image, .zero, paint);

    final darkening = Paint()
      ..filterQuality = .low
      ..blendMode = .modulate;
    if (!isRecolored) return canvas.drawImage(image, .zero, darkening);

    // With a color matrix, Flutter forgets the blend mode of a picture.
    final recolored = _paint(
      image.width,
      image.height,
      (canvas) => canvas.drawImage(image, .zero, paint),
    );
    canvas.drawImage(recolored, .zero, darkening);
    recolored.dispose();
  }
}

Image _paint(int width, int height, void Function(Canvas canvas) paint) {
  final recorder = PictureRecorder();
  paint(Canvas(recorder));
  final picture = recorder.endRecording();
  // Any other format is kept with lossy compression on a Mac.
  final image = picture.toImageSync(width, height, targetFormat: .rgbaFloat32);
  picture.dispose();
  return image;
}

final class _KeptPicture() {
  Image? image;
  bool darkens = false;
}

/// Android fades a color to nothing without darkening it on the way, but
/// Flutter mixes in the black of a color that can't be seen.
List<Color> _blend(Color from, Color to) {
  final start = from.a == 0 ? to.withValues(alpha: 0) : from;
  final end = to.a == 0 ? from.withValues(alpha: 0) : to;
  return [start, end];
}

final class _Numbers(final Float32List _values) {
  int at = 0;

  bool get hasMore => at < _values.length;

  double next() => _values[at++];

  int whole() => next().toInt();

  bool flag() => next() != 0;

  Offset point() => Offset(next(), next());

  Rect rect() => Rect.fromLTRB(next(), next(), next(), next());

  Color color() => Color(whole() << 16 | whole());

  Float32List list(int count) =>
      Float32List.sublistView(_values, at, at += count);
}
