import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/native/apollo_shared.dart';
import 'package:flutter/foundation.dart';

/// Plays what a [_drawing] in Kotlin draws. Kotlin hands out every frame once,
/// and sends a path or a picture only with the first frame that needs it. So a
/// drawing has one player for as long as it lives, whatever shows it.
final class KotlinPlayer({
  required final KotlinDrawing _drawing,

  /// Has to hold every shader before Kotlin draws with it.
  required final DrawingShaders _shaders,
}) {
  late final _player = DrawingPlayer(shaders: _shader);
  final _picture = ValueNotifier<Picture?>(null);
  List<String> _shaderNames = const [];
  bool _isDisposed = false;

  /// The last frame, so that another window can go on with it at once.
  ValueListenable<Picture?> get picture => _picture;

  /// Lays out new text, without which Kotlin can't draw it.
  void measure() => _drawing.measure(_player.measure);

  /// Takes the frame that Kotlin has drawn. Does nothing after [dispose], as a
  /// window can want one more frame while it closes.
  void play() {
    if (_isDisposed) return;
    final recorder = PictureRecorder();
    _player.play(_drawing.takeFrame(), Canvas(recorder));
    final last = _picture.value;
    _picture.value = recorder.endRecording();
    last?.dispose();
  }

  /// So that the next window doesn't start with an old frame.
  void clear() {
    final last = _picture.value;
    _picture.value = null;
    last?.dispose();
  }

  FragmentShader _shader(int number) {
    if (number >= _shaderNames.length) _shaderNames = _drawing.shaderNames;
    return _shaders[_shaderNames[number]];
  }

  void dispose() {
    _isDisposed = true;
    clear();
    _picture.dispose();
    _player.dispose();
  }
}
