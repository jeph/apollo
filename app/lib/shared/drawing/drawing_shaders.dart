import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _channel = MethodChannel('apollo/shaders');

typedef ShaderCompile = Future<void> Function(
  List<String> names, {
  required bool inPictures,
});

/// Shaders that are ready to draw. Drawing a large one for the first time can
/// take a Mac seconds, in which no window of Apollo is drawn. So another engine
/// does that first, because macOS keeps the result for the app.
final class DrawingShaders({final ShaderCompile? _compile}) {
  final _loading = <String, Future<void>>{};
  final _ready = <String, FragmentShader>{};

  /// Each one is compiled for what it draws into: with [inPictures] only kept
  /// pictures, as for hats, otherwise a window.
  Future<void> load(Iterable<String> names, {bool inPictures = false}) async {
    final missing = [
      for (final name in names)
        if (!_loading.containsKey(name)) name,
    ];
    final loading = _load(missing, inPictures: inPictures);
    for (final name in missing) {
      _loading[name] = loading;
    }
    await Future.wait([for (final name in names) _loading[name]!]);
  }

  FragmentShader operator [](String name) =>
      _ready[name] ?? (throw StateError('Load the shader $name first'));

  Future<void> _load(List<String> names, {required bool inPictures}) async {
    if (names.isEmpty) return;
    await _compile?.call(names, inPictures: inPictures);
    for (final name in names) {
      _ready[name] = await _drawOnce(name, inPictures: inPictures);
    }
  }
}

Future<void> compileOnSecondEngine(
  List<String> names, {
  required bool inPictures,
}) => _channel.invokeMethod('compile', {
  'names': names,
  'inPictures': inPictures,
});

/// What the second engine runs instead of the app.
Future<void> runShaderCompiler() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  _channel.setMethodCallHandler((call) async {
    final request = call.arguments as Map;
    final names = (request['names'] as List).cast<String>();
    final inPictures = request['inPictures'] as bool;
    await _drawAllOnce(names, inPictures: inPictures);
    if (inPictures) return;
    // Until its view has drawn, an engine uses the colors of ordinary screens,
    // and then those of wide-gamut ones. Apollo's windows can be on either.
    runApp(const ColoredBox(color: Color(0xFFFFFFFF)));
    await binding.endOfFrame;
    await _drawAllOnce(names, inPictures: false);
  });
  return _channel.invokeMethod('ready');
}

Future<void> _drawAllOnce(
  List<String> names, {
  required bool inPictures,
}) async {
  for (final name in names) {
    await _drawOnce(name, inPictures: inPictures);
  }
}

Future<FragmentShader> _drawOnce(
  String name, {
  required bool inPictures,
}) async {
  final program = await FragmentProgram.fromAsset('shaders/pip/$name.frag');
  final shader = program.fragmentShader();
  final recorder = PictureRecorder();
  Canvas(recorder).drawRect(
    const .fromLTWH(0, 0, 1, 1),
    Paint()
      ..isAntiAlias = false
      ..shader = shader,
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(
    1,
    1,
    targetFormat: inPictures ? .rgbaFloat32 : .dontCare,
  );
  await image.toByteData();
  image.dispose();
  picture.dispose();
  return shader;
}
