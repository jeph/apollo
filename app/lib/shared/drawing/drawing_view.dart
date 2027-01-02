import 'dart:async';
import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/native/apollo_shared.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Shows a [drawing], whose pixels are those of the display, and repaints
/// nothing else. Keep it in the tree for as long as the [drawing] lives, since
/// each frame builds on the ones before.
class const DrawingView({
  required final KotlinDrawing drawing,

  /// Has to hold every shader before Kotlin draws with it.
  required final DrawingShaders shaders,

  /// Draws the frame for a time in Kotlin. Returns how many frames a second it
  /// wants from here on, as an even part of the display's refresh rate, or null
  /// to rest until [repaint].
  required final double? Function(Duration now, double refreshRate) draw,
  required final Listenable repaint,
  required final bool isShown,
  super.key,
}) extends StatefulWidget {
  @override
  State<DrawingView> createState() => _DrawingViewState();
}

class _DrawingViewState extends State<DrawingView> {
  late final _player = DrawingPlayer(shaders: _shader);
  final _picture = ValueNotifier<Picture?>(null);
  List<String> _shaderNames = const [];
  Timer? _timer;
  int? _frame;

  @override
  void initState() {
    super.initState();
    widget.repaint.addListener(_drawSoon);
    _drawSoon();
  }

  @override
  void didUpdateWidget(DrawingView old) {
    super.didUpdateWidget(old);
    assert(widget.drawing == old.drawing, 'Another drawing needs another key');
    if (widget.repaint != old.repaint) {
      old.repaint.removeListener(_drawSoon);
      widget.repaint.addListener(_drawSoon);
    }
    if (widget.isShown != old.isShown) widget.isShown ? _drawSoon() : _stop();
  }

  @override
  void dispose() {
    _stop();
    widget.repaint.removeListener(_drawSoon);
    _player.dispose();
    _picture.value?.dispose();
    _picture.dispose();
    super.dispose();
  }

  FragmentShader _shader(int number) {
    if (number >= _shaderNames.length) {
      _shaderNames = widget.drawing.shaderNames;
    }
    return widget.shaders[_shaderNames[number]];
  }

  void _stop() {
    _timer?.cancel();
    if (_frame case final frame?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _frame = null;
  }

  void _drawSoon() {
    if (!widget.isShown) return;
    _timer?.cancel();
    _frame ??= SchedulerBinding.instance.scheduleFrameCallback(_draw);
  }

  void _draw(Duration now) {
    _frame = null;
    final refreshRate = View.of(context).display.refreshRate;
    final rate = widget.draw(now, refreshRate);
    final recorder = PictureRecorder();
    _player.play(widget.drawing.takeFrame(), Canvas(recorder));
    _picture.value?.dispose();
    _picture.value = recorder.endRecording();
    if (rate != null) _drawAfter((refreshRate / rate).round(), refreshRate);
  }

  void _drawAfter(int refreshes, double refreshRate) {
    if (refreshes <= 1) return _drawSoon();
    final wait = (refreshes - 0.5) / refreshRate;
    _timer = Timer(Duration(microseconds: (wait * 1e6).round()), _drawSoon);
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _PicturePainter(_picture, View.of(context).devicePixelRatio),
      size: .infinite,
    ),
  );
}

class _PicturePainter(
  final ValueNotifier<Picture?> _picture,
  final double _pixelRatio,
) extends CustomPainter {
  this : super(repaint: _picture);

  @override
  void paint(Canvas canvas, Size size) {
    final picture = _picture.value;
    if (picture == null) return;
    canvas
      ..scale(1 / _pixelRatio)
      ..drawPicture(picture);
  }

  @override
  bool shouldRepaint(_PicturePainter old) => _pixelRatio != old._pixelRatio;
}
