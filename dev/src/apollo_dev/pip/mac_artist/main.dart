import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

typedef _Frame = ({int length, List<String> pictures});
typedef _Scene = ({List<String> programs, List<_Frame> frames});

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final [frames, output] = arguments;
  try {
    await _drawAll(Directory(frames), Directory(output));
  } on Object catch (error, stack) {
    stderr.writeln('$error\n$stack');
    await stderr.flush();
    exit(1);
  }
  exit(0);
}

Future<void> _drawAll(Directory frames, Directory output) async {
  final list = jsonDecode(
    await File('${frames.path}/frames.json').readAsString(),
  ) as Map;
  final shaders = <String, FragmentShader>{};
  for (final name in (list['shaders'] as List).cast<String>()) {
    shaders[name] = (await FragmentProgram.fromAsset('shaders/$name.frag'))
        .fragmentShader();
  }
  final bytes = await File('${frames.path}/frames.bin').readAsBytes();
  final steps = bytes.buffer.asFloat32List(bytes.offsetInBytes);
  final side = list['side'] as int;
  final used = <String>{};
  var at = 0;
  for (final scene in (list['scenes'] as List).map(_readScene)) {
    used.addAll(scene.programs);
    final player = DrawingPlayer(
      shaders: (number) => shaders[scene.programs[number]]!,
    );
    for (final frame in scene.frames) {
      final picture = _Recorded(player, steps.sublist(at, at += frame.length));
      for (final name in frame.pictures) {
        await picture.save(side, output, name);
      }
      picture.dispose();
    }
    player.dispose();
  }
  final unused = shaders.keys.toSet().difference(used);
  if (unused.isNotEmpty) {
    throw StateError('No picture shows ${unused.join(', ')}');
  }
}

_Scene _readScene(Object? scene) {
  final {'programs': List<Object?> programs, 'frames': List<Object?> frames} =
      scene! as Map;
  return (
    programs: programs.cast(),
    frames: [
      for (final [length as int, pictures as List<Object?>]
          in frames.cast<List<Object?>>())
        (length: length, pictures: pictures.cast()),
    ],
  );
}

/// A frame, and what of it comes from shaders. Android and Flutter smooth the
/// edges of everything else differently.
class _Recorded {
  _Recorded(DrawingPlayer player, Float32List steps) {
    final canvas = _TwoCanvases(Canvas(_all), Canvas(_shaders));
    player.play(steps, canvas);
    hasShapes = canvas.hasShapes;
  }

  final _all = PictureRecorder();
  final _shaders = PictureRecorder();
  late final bool hasShapes;
  late final _everything = _all.endRecording();
  late final _onlyShaders = _shaders.endRecording();

  Future<void> save(int side, Directory output, String name) async {
    await _write(_everything, side, File('${output.path}/$name.png'));
    if (!hasShapes) return;
    await _write(_onlyShaders, side, File('${output.path}/shaders/$name.png'));
  }

  Future<void> _write(Picture picture, int side, File file) async {
    final image = picture.toImageSync(side, side);
    final png = await image.toByteData(format: ImageByteFormat.png);
    image.dispose();
    await file.writeAsBytes(png!.buffer.asUint8List());
  }

  void dispose() {
    _everything.dispose();
    _onlyShaders.dispose();
  }
}

class _TwoCanvases implements Canvas {
  _TwoCanvases(this._all, this._shaders);

  final Canvas _all;
  final Canvas _shaders;
  bool hasShapes = false;

  void _onBoth(void Function(Canvas canvas) draw) {
    draw(_all);
    draw(_shaders);
  }

  void _shape(void Function(Canvas canvas) draw) {
    hasShapes = true;
    draw(_all);
  }

  @override
  void save() => _onBoth((canvas) => canvas.save());

  @override
  void restore() => _onBoth((canvas) => canvas.restore());

  @override
  void translate(double dx, double dy) =>
      _onBoth((canvas) => canvas.translate(dx, dy));

  @override
  void scale(double sx, [double? sy]) =>
      _onBoth((canvas) => canvas.scale(sx, sy));

  @override
  void rotate(double radians) => _onBoth((canvas) => canvas.rotate(radians));

  @override
  void drawImage(Image image, Offset offset, Paint paint) =>
      _onBoth((canvas) => canvas.drawImage(image, offset, paint));

  @override
  void drawRect(Rect rect, Paint paint) => paint.shader is FragmentShader
      ? _onBoth((canvas) => canvas.drawRect(rect, paint))
      : _shape((canvas) => canvas.drawRect(rect, paint));

  @override
  void drawCircle(Offset center, double radius, Paint paint) =>
      _shape((canvas) => canvas.drawCircle(center, radius, paint));

  @override
  void drawPath(Path path, Paint paint) =>
      _shape((canvas) => canvas.drawPath(path, paint));

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName} is new here');
}
