import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/native/apollo_shared.dart';

/// Plays what a [_drawing] in Kotlin draws. Kotlin hands out every frame once,
/// and sends a path or a picture only with the first frame that needs it. So a
/// drawing has one player for as long as it lives, whatever shows it.
final class KotlinPlayer({
  required final KotlinDrawing _drawing,

  /// Has to hold every shader before Kotlin draws with it.
  required final DrawingShaders _shaders,
}) {
  late final _player = DrawingPlayer(shaders: _shader);
  List<String> _shaderNames = const [];

  /// Takes the frame that Kotlin has drawn.
  Picture play() {
    final recorder = PictureRecorder();
    _player.play(_drawing.takeFrame(), Canvas(recorder));
    return recorder.endRecording();
  }

  FragmentShader _shader(int number) {
    if (number >= _shaderNames.length) _shaderNames = _drawing.shaderNames;
    return _shaders[_shaderNames[number]];
  }

  void dispose() => _player.dispose();
}
