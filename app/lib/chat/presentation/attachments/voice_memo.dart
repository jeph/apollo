import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:material_ui/material_ui.dart';

class VoiceMemo extends StatefulWidget {
  const new({
    required this.playback,
    required this.load,
    required this.onOpen,
    super.key,
  });

  final VoicePlayback playback;
  final Future<Uint8List> Function() load;
  final VoidCallback onOpen;

  @override
  State<VoiceMemo> createState() => _VoiceMemoState();
}

class _VoiceMemoState extends State<VoiceMemo> with WidgetsBindingObserver {
  VoiceTrack? _track;
  StreamSubscription<Duration>? _positions;
  StreamSubscription<bool>? _playing;
  bool _failed = false;
  bool _active = false;
  bool _muted = false;
  double _speed = 1;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.load();
      if (!mounted) return;
      final track = await widget.playback.open(bytes);
      if (!mounted) {
        await track.close();
        return;
      }
      _positions = track.positions.listen((value) {
        setState(() => _position = value);
      });
      _playing = track.playing.listen((value) {
        setState(() => _active = value);
      });
      setState(() => _track = track);
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _active) {
      unawaited(_track?.pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_positions?.cancel());
    unawaited(_playing?.cancel());
    unawaited(_track?.close());
    super.dispose();
  }

  Future<void> _control(Future<void> Function() action) async {
    try {
      await action();
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t play this voice message.')),
      );
    }
  }

  Future<void> _changeSpeed() async {
    final next = _speed == 2 ? 1.0 : _speed + 0.5;
    await _track!.setSpeed(next);
    if (mounted) setState(() => _speed = next);
  }

  Future<void> _toggleSound() async {
    final muted = !_muted;
    await _track!.setMuted(muted: muted);
    if (mounted) setState(() => _muted = muted);
  }

  void _seek(double fraction) {
    final position = _track!.duration * fraction.clamp(0, 1);
    setState(() => _position = position);
    unawaited(_control(() => _track!.seek(position)));
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final track = _track;
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: Semantics(
        onLongPressHint: 'Open voice message file',
        child: GestureDetector(
          onLongPress: widget.onOpen,
          child: Material(
            color: colors.raise,
            shape: StadiumBorder(side: BorderSide(color: colors.line2)),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _playButton(),
                    if (_failed) ...[
                      TextButton(
                        onPressed: _retry,
                        child: const Text('Tap to retry'),
                      ),
                      IconButton(
                        tooltip: 'Open voice message file',
                        onPressed: widget.onOpen,
                        color: colors.ink2,
                        icon: const Icon(Icons.file_download_outlined),
                      ),
                    ] else ...[
                      ..._timeline(colors),
                      IconButton(
                        tooltip: _muted ? 'Unmute' : 'Mute',
                        onPressed: track == null
                            ? null
                            : () => unawaited(_control(_toggleSound)),
                        color: colors.ink2,
                        icon: Icon(
                          _muted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _timeline(ApolloColors colors) {
    final track = _track;
    final duration = track?.duration ?? Duration.zero;
    final time = _active || _position > Duration.zero
        ? _position
        : Duration(seconds: math.max(1, duration.inSeconds));
    return [
      const SizedBox(width: 8),
      _Waveform(
        samples: track?.samples ?? const [],
        progress: track == null
            ? 0
            : _position.inMilliseconds / duration.inMilliseconds,
        onSeek: track == null ? null : _seek,
      ),
      const SizedBox(width: 12),
      Text(
        track == null ? '–:––' : _clock(time),
        style: ApolloTypography.message(colors).copyWith(
          color: colors.ink2,
          fontSize: 16,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(width: 6),
      _SpeedButton(
        speed: _speed,
        onTap: track == null ? null : () => unawaited(_control(_changeSpeed)),
      ),
    ];
  }

  Widget _playButton() {
    final track = _track;
    final loading = track == null && !_failed;
    return IconButton(
      tooltip: _failed
          ? 'Retry voice message'
          : _active
          ? 'Pause voice message'
          : 'Play voice message',
      padding: EdgeInsets.zero,
      onPressed: _failed
          ? _retry
          : track == null
          ? null
          : () => unawaited(_control(_active ? track.pause : track.play)),
      icon: CircleAvatar(
        radius: 18,
        backgroundColor: ApolloColors.voicePlay,
        foregroundColor: ApolloColors.voicePlayInk,
        child: loading
            ? const SizedBox.square(
                dimension: 17,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: ApolloColors.voicePlayInk,
                ),
              )
            : Icon(
                _failed
                    ? Icons.refresh_rounded
                    : _active
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size: 27,
              ),
      ),
    );
  }
}

String _clock(Duration time) {
  final seconds = time.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${time.inMinutes}:$seconds';
}

class _SpeedButton extends StatelessWidget {
  const new({required this.speed, required this.onTap});
  final double speed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final label = speed == 1.5 ? '1.5X' : '${speed.toInt()}X';
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 5),
          child: Container(
            constraints: const BoxConstraints(minWidth: 38),
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 5),
            decoration: BoxDecoration(
              color: colors.popSunk,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              semanticsLabel: 'Playback speed $label',
              style: ApolloTypography.caption(colors)
                  .copyWith(fontWeight: FontWeight.w700, color: colors.ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _Waveform extends StatelessWidget {
  const new({
    required this.samples,
    required this.progress,
    required this.onSeek,
  });
  final List<double> samples;
  final double progress;
  final ValueChanged<double>? onSeek;

  @override
  Widget build(BuildContext context) {
    final width = (samples.length * 6.0).clamp(44.0, 78.0);
    final colors = context.apolloColors;
    final seek = onSeek;
    final percent = (progress * 100).round();
    return Semantics(
      container: true,
      slider: true,
      label: 'Voice message position',
      value: '$percent%',
      increasedValue: '${math.min(percent + 10, 100)}%',
      decreasedValue: '${math.max(percent - 10, 0)}%',
      onIncrease: seek == null ? null : () => seek(progress + 0.1),
      onDecrease: seek == null ? null : () => seek(progress - 0.1),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (event) => seek?.call(event.localPosition.dx / width),
        onHorizontalDragUpdate: (event) =>
            seek?.call(event.localPosition.dx / width),
        child: CustomPaint(
          size: Size(width, 48),
          painter: _Bars(samples, progress, colors.ink2, colors.accent),
        ),
      ),
    );
  }
}

class _Bars extends CustomPainter {
  const new(this.samples, this.progress, this.idle, this.played);
  final List<double> samples;
  final double progress;
  final Color idle;
  final Color played;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    if (samples.isEmpty) {
      final start = size.centerLeft(Offset.zero);
      canvas.drawLine(
        start,
        size.centerRight(Offset.zero),
        paint..color = idle,
      );
      if (progress > 0) {
        canvas.drawLine(
          start,
          start.translate(size.width * progress, 0),
          paint..color = played,
        );
      }
      return;
    }
    const minimumPeak = 0.02;
    final peak = samples.fold<double>(minimumPeak, math.max);
    for (var i = 0; i < samples.length; i++) {
      final fraction = (i + 0.5) / samples.length;
      final x = size.width * fraction;
      final half = 10 * samples[i] / peak;
      paint.color = fraction <= progress ? played : idle;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars oldDelegate) =>
      oldDelegate.samples != samples ||
      oldDelegate.progress != progress ||
      oldDelegate.idle != idle ||
      oldDelegate.played != played;
}
