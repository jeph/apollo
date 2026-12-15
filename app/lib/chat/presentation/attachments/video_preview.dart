import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/presentation/attachments/attachment_preview.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

class VideoPoster extends StatelessWidget {
  const new({required this.image, super.key});

  final Uint8List? image;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: ColoredBox(
      color: context.apolloColors.sunk,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          if (image case final bytes?) Image.memory(bytes, fit: BoxFit.cover),
          const Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black54,
              ),
              child: Padding(
                padding: EdgeInsets.all(10),
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 36,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class VideoPreview extends StatefulWidget {
  const new({
    required this.name,
    required this.load,
    required this.save,
    required this.onFrame,
    required this.pauseAudio,
    super.key,
  });

  final String name;
  final Future<({File file, Directory? temporary})> Function(
    void Function(double),
  )
  load;
  final Future<bool> Function(File) save;
  final void Function(Uint8List)? onFrame;
  final Future<void> Function() pauseAudio;

  @override
  State<VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<VideoPreview>
    with WidgetsBindingObserver {
  final GlobalKey _boundary = GlobalKey();
  VideoPlayerController? _player;
  File? _file;
  Directory? _temporary;
  double? _progress;
  bool _failed = false;
  bool _fullscreen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final loaded = await widget.load((value) {
        if (mounted) setState(() => _progress = value);
      });
      if (!mounted) {
        await _discardTemporary(loaded.temporary);
        return;
      }
      _temporary = loaded.temporary;
      final player = VideoPlayerController.file(loaded.file);
      setState(() {
        _file = loaded.file;
        _player = player;
      });
      await player.initialize();
      if (!mounted) return;
      if (!player.value.isInitialized) {
        setState(() => _failed = true);
        return;
      }
      if (widget.onFrame != null) player.addListener(_captureWhenPlaying);
      setState(() {});
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _captureWhenPlaying() {
    final player = _player!;
    if (player.value.position == Duration.zero) return;
    player.removeListener(_captureWhenPlaying);
    unawaited(_capture());
  }

  Future<void> _capture() async {
    await WidgetsBinding.instance.endOfFrame;
    final target = _boundary.currentContext?.findRenderObject();
    if (target is! RenderRepaintBoundary || target.size.isEmpty) return;
    try {
      final frame = await target.toImage(
        pixelRatio: 360 / target.size.longestSide,
      );
      try {
        final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
        if (mounted && bytes != null) {
          widget.onFrame?.call(Uint8List.sublistView(bytes));
        }
      } finally {
        frame.dispose();
      }
    } on Exception {
      // Playback can continue if the platform cannot snapshot its texture.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused) &&
        _player?.value.isPlaying == true) {
      unawaited(_control(_player!.pause));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  Future<void> _release() async {
    final temporary = _temporary;
    try {
      await _player?.dispose();
    } finally {
      await _discardTemporary(temporary);
    }
  }

  Future<void> _discardTemporary(Directory? temporary) async {
    try {
      await temporary?.delete(recursive: true);
    } on PathNotFoundException {
      // The OS may have reclaimed the temporary directory.
    }
  }

  Future<void> _control(Future<void> Function() action) async {
    try {
      await action();
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _play() async {
    await widget.pauseAudio();
    if (mounted && ModalRoute.isCurrentOf(context) == true) {
      await _player!.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    final player = _player;
    final failed = _failed || (player?.value.hasError ?? false);
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _fullscreen) setState(() => _fullscreen = false);
      },
      child: Scaffold(
        backgroundColor: _fullscreen ? Colors.black : null,
        appBar: _fullscreen
            ? null
            : AppBar(
                title: Text(widget.name, overflow: TextOverflow.ellipsis),
                actions: [
                  if (file != null)
                    SaveAttachmentButton(
                      tooltip: 'Save file',
                      save: () async {
                        if (player != null && player.value.isPlaying) {
                          await _control(player.pause);
                        }
                        return await widget.save(file);
                      },
                    ),
                ],
              ),
        body: SafeArea(
          child: Center(
            child: switch (player) {
              _ when failed => _failure(),
              final controller? when controller.value.isInitialized => _viewer(
                controller,
              ),
              _ => CircularProgressIndicator(
                value: file == null ? _progress : null,
                semanticsLabel: 'Loading video',
              ),
            },
          ),
        ),
      ),
    );
  }

  Widget _failure() => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Text(
          _file == null
              ? 'Couldn’t download this video.'
              : 'This video can’t play on this device. '
                    'Save it to open in another app.',
          textAlign: TextAlign.center,
        ),
        if (_file == null)
          FilledButton(
            onPressed: () {
              setState(() {
                _failed = false;
                _progress = null;
              });
              unawaited(_load());
            },
            child: const Text('Try again'),
          ),
        if (_fullscreen)
          IconButton(
            tooltip: 'Exit fullscreen',
            onPressed: () => setState(() => _fullscreen = false),
            icon: const Icon(Icons.fullscreen_exit),
          ),
      ],
    ),
  );

  Widget _viewer(VideoPlayerController player) => ValueListenableBuilder(
    valueListenable: player,
    child: AspectRatio(
      aspectRatio: player.value.aspectRatio,
      child: RepaintBoundary(key: _boundary, child: VideoPlayer(player)),
    ),
    builder: (context, value, video) {
      if (value.hasError) return _failure();
      final toggle = value.isPlaying ? player.pause : _play;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: GestureDetector(
              onTap: () => _control(toggle),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  video!,
                  if (value.isBuffering && value.isPlaying)
                    const CircularProgressIndicator()
                  else if (!value.isPlaying)
                    const Icon(
                      Icons.play_circle_filled,
                      size: 64,
                      color: Colors.white,
                      shadows: [Shadow(blurRadius: 12)],
                    ),
                ],
              ),
            ),
          ),
          _controls(player, value, toggle),
        ],
      );
    },
  );

  Widget _controls(
    VideoPlayerController player,
    VideoPlayerValue value,
    Future<void> Function() toggle,
  ) => ColoredBox(
    color: Colors.black,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: value.isPlaying ? 'Pause' : 'Play',
            color: Colors.white,
            onPressed: () => _control(toggle),
            icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
          ),
          Expanded(
            child: VideoProgressIndicator(
              player,
              allowScrubbing: true,
              padding: const EdgeInsets.symmetric(vertical: 20),
              colors: VideoProgressColors(
                playedColor: context.apolloColors.accent,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${_time(value.position)} / ${_time(value.duration)}',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
          IconButton(
            tooltip: value.volume == 0 ? 'Unmute' : 'Mute',
            color: Colors.white,
            onPressed: () =>
                _control(() => player.setVolume(value.volume == 0 ? 1 : 0)),
            icon: Icon(value.volume == 0 ? Icons.volume_off : Icons.volume_up),
          ),
          IconButton(
            tooltip: _fullscreen ? 'Exit fullscreen' : 'Fullscreen',
            color: Colors.white,
            onPressed: () => setState(() => _fullscreen = !_fullscreen),
            icon: Icon(_fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
          ),
        ],
      ),
    ),
  );
}

String _time(Duration time) {
  final seconds = time.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${time.inMinutes}:$seconds';
}
