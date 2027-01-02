import 'dart:async';
import 'dart:ui';

import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Lets a [player] play and shows it. Of several views with the same player,
/// only one may be shown at a time.
class const DrawingView({
  required final KotlinPlayer player,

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
    super.dispose();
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
    widget.player.play();
    if (rate != null) _drawAfter((refreshRate / rate).round(), refreshRate);
  }

  void _drawAfter(int refreshes, double refreshRate) {
    if (refreshes <= 1) return _drawSoon();
    final wait = (refreshes - 0.5) / refreshRate;
    _timer = Timer(Duration(microseconds: (wait * 1e6).round()), _drawSoon);
  }

  @override
  Widget build(BuildContext context) =>
      PlayedPicture(player: widget.player, isShown: widget.isShown);
}

/// The last frame of a [player], whose pixels are those of the display.
/// Repaints nothing else.
class const PlayedPicture({
  required final KotlinPlayer player,
  required final bool isShown,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: isShown
          ? _PicturePainter(
              player.picture,
              MediaQuery.devicePixelRatioOf(context),
            )
          : null,
      size: .infinite,
    ),
  );
}

class _PicturePainter(
  final ValueListenable<Picture?> _picture,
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
