import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Says whether the microphone is on, and whether it hears the user.
class MicrophoneStatus extends StatefulWidget {
  const new({required this.soundLevel, super.key});

  /// From 0 to 1. Null until the microphone is on.
  final ValueListenable<double?> soundLevel;

  @override
  State<MicrophoneStatus> createState() => _MicrophoneStatusState();
}

class _MicrophoneStatusState extends State<MicrophoneStatus> {
  static const _voiceLevel = 0.4;
  static const _pauseBetweenWords = Duration(milliseconds: 700);

  Timer? _pause;

  @override
  void initState() {
    super.initState();
    widget.soundLevel.addListener(_follow);
  }

  @override
  void didUpdateWidget(MicrophoneStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.soundLevel == widget.soundLevel) return;
    oldWidget.soundLevel.removeListener(_follow);
    widget.soundLevel.addListener(_follow);
  }

  @override
  void dispose() {
    widget.soundLevel.removeListener(_follow);
    _pause?.cancel();
    super.dispose();
  }

  bool get _isLoud => (widget.soundLevel.value ?? 0) >= _voiceLevel;

  void _follow() {
    if (!_isLoud) return;
    final wasQuiet = _pause == null;
    _awaitPause();
    if (wasQuiet) setState(() {});
  }

  void _awaitPause() {
    _pause?.cancel();
    _pause = Timer(_pauseBetweenWords, () {
      // A steady voice doesn't change the level, so nothing is reported.
      if (_isLoud) return _awaitPause();
      setState(() => _pause = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final still = MediaQuery.disableAnimationsOf(context);
    final hearsUser = _pause != null;
    return ValueListenableBuilder(
      valueListenable: widget.soundLevel,
      builder: (context, level, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
        child: Row(
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: level ?? 0),
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              builder: (_, shown, _) => CustomPaint(
                size: const Size(34, 24),
                painter: _SoundPainter(
                  shown,
                  level == null ? colors.ink3 : colors.accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                level == null
                    ? 'Turning on the microphone'
                    : hearsUser
                    ? 'Hearing you'
                    : 'Microphone is on',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ApolloTypography.segmentLabel(
                  hearsUser ? colors.accent : colors.ink2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dots that grow into bars with the sound.
class _SoundPainter extends CustomPainter {
  const new(this.level, this.color);

  static const _shares = [0.45, 0.8, 1.0, 0.7, 0.4];
  static const _thickness = 4.0;

  final double level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = _thickness
      ..strokeCap = StrokeCap.round;
    final gap = (size.width - _thickness) / (_shares.length - 1);
    for (final (index, share) in _shares.indexed) {
      final reach = math.max(
        0.01,
        (size.height - _thickness) / 2 * level * share,
      );
      final middle = Offset(_thickness / 2 + gap * index, size.height / 2);
      canvas.drawLine(
        middle.translate(0, -reach),
        middle.translate(0, reach),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SoundPainter oldDelegate) =>
      oldDelegate.level != level || oldDelegate.color != color;
}
