import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:material_ui/material_ui.dart';

class VoiceButton extends StatefulWidget {
  const new({
    required this.enabled,
    required this.recorder,
    required this.onRecorded,
    required this.onError,
    super.key,
  });

  final bool enabled;
  final VoiceRecorder Function() recorder;
  final ValueChanged<OutgoingAttachment> onRecorded;
  final ValueChanged<String?> onError;

  @override
  State<VoiceButton> createState() => _VoiceButtonState();
}

class _VoiceButtonState extends State<VoiceButton> with WidgetsBindingObserver {
  static const _minimum = Duration(milliseconds: 500);
  static const _maximum = Duration(minutes: 10);
  static const _cancelDistance = 64.0;
  final _tooltip = GlobalKey<TooltipState>();
  int? _pointer;
  double _origin = 0;
  bool _busy = false;
  VoiceRecording? _recording;
  Timer? _limit;
  Timer? _minimumHold;
  bool _armed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(VoiceButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    super.dispose();
  }

  void _cancel() {
    if (_pointer == null) return;
    unawaited(_release(send: false));
  }

  Future<void> _start(PointerDownEvent event) async {
    if (_busy || !widget.enabled) return;
    widget.onError(null);
    _pointer = event.pointer;
    _origin = event.position.dx;
    setState(() => _busy = true);
    try {
      final result = await widget.recorder().start();
      final take = result.recording;
      if (take == null) {
        _reset();
        if (!mounted) return;
        if (result.access == MicrophoneAccess.denied) {
          widget.onError(
            'Allow microphone access in Settings to send voice messages.',
          );
        } else {
          _tooltip.currentState?.ensureTooltipVisible();
        }
        return;
      }
      if (!mounted || _pointer == null) {
        await take.cancel();
        _reset();
        return;
      }
      setState(() => _recording = take);
      _minimumHold = Timer(_minimum, () => setState(() => _armed = true));
      _limit = Timer(_maximum, () {
        _cancel();
        widget.onError(
          'Recording discarded. Keep voice messages under '
          '${_maximum.inMinutes} minutes.',
        );
      });
    } on Exception {
      _reset();
      if (mounted) widget.onError('Couldn’t start the microphone. Try again.');
    }
  }

  void _reset() {
    _busy = false;
    _armed = false;
    _pointer = null;
    _recording = null;
    if (mounted) setState(() {});
  }

  Future<void> _release({required bool send}) async {
    _pointer = null;
    _minimumHold?.cancel();
    _limit?.cancel();
    final recording = _recording;
    if (recording == null) return;
    try {
      if (!send || !_armed) {
        await recording.cancel();
        return;
      }
      final attachment = await recording.finish();
      if (mounted && widget.enabled) widget.onRecorded(attachment);
    } on Exception {
      if (mounted) widget.onError('Couldn’t save your recording. Try again.');
    } finally {
      _reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final active = _recording != null;
    const label = 'Hold to record a voice message';
    return Semantics(
      label: label,
      button: true,
      enabled: widget.enabled,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => unawaited(_start(event)),
        onPointerMove: (event) {
          if (event.pointer == _pointer &&
              _origin - event.position.dx >= _cancelDistance) {
            _cancel();
          }
        },
        onPointerCancel: (event) {
          if (event.pointer == _pointer) _cancel();
        },
        onPointerUp: (event) {
          if (event.pointer == _pointer) unawaited(_release(send: true));
        },
        child: Tooltip(
          key: _tooltip,
          message: active
              ? (_armed
                    ? 'Release to send · Slide left to cancel'
                    : 'Keep holding to record')
              : label,
          excludeFromSemantics: true,
          preferBelow: false,
          child: AnimatedScale(
            scale: active ? 1.15 : 1,
            duration: const Duration(milliseconds: 140),
            child: AnimatedContainer(
              width: 40,
              height: 40,
              duration: const Duration(milliseconds: 140),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? colors.alert
                    : widget.enabled
                    ? colors.accent
                    : colors.line2,
              ),
              child: Icon(
                _armed ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                color: widget.enabled ? colors.accentInk : colors.ink3,
                size: 22,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
