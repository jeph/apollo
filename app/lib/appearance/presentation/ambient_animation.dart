import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Moves every running [AmbientAnimation] on in the same frame, as often as the
/// one that needs the most frames.
final class AmbientClock() {
  /// Asks for a frame a little early, or it would come one refresh of the
  /// display too late. Less than a refresh at 120 Hz.
  static const _lead = Duration(milliseconds: 5);

  final _rates = <ValueSetter<Duration>, int>{};
  Duration _step = Duration.zero;
  Duration? _lastFrame;
  Timer? _timer;
  int? _frameRequest;
  bool _paused = false;

  bool get paused => _paused;

  set paused(bool value) {
    _paused = value;
    _sync();
  }

  /// Tells [advance] in every frame how much time has passed.
  void add(ValueSetter<Duration> advance, {required int framesPerSecond}) {
    _rates[advance] = framesPerSecond;
    _sync();
  }

  void remove(ValueSetter<Duration> advance) {
    _rates.remove(advance);
    _sync();
  }

  void dispose() => _stop();

  void _sync() {
    if (_paused || _rates.isEmpty) return _stop();
    if (_timer == null && _frameRequest == null) _waitForNextFrame();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (_frameRequest case final request?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(request);
    }
    _frameRequest = null;
    _lastFrame = null;
  }

  void _waitForNextFrame() {
    final rate = _rates.values.reduce(math.max);
    _step = Duration(microseconds: Duration.microsecondsPerSecond ~/ rate);
    _timer = Timer(_step - _lead, () {
      _timer = null;
      _frameRequest = SchedulerBinding.instance.scheduleFrameCallback(_advance);
    });
  }

  void _advance(Duration now) {
    _frameRequest = null;
    final elapsed = now - (_lastFrame ?? now - _step);
    _lastFrame = now;
    _waitForNextFrame();
    for (final advance in _rates.keys) {
      advance(elapsed);
    }
  }
}

/// Runs the [AmbientAnimation]s below it while the app has the focus.
class const AmbientScope({required final Widget child, super.key})
    extends StatefulWidget {
  @override
  State<AmbientScope> createState() => _AmbientScopeState();
}

class _AmbientScopeState()
    extends State<AmbientScope>
    with WidgetsBindingObserver {
  final _clock = AmbientClock();

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance..addObserver(this);
    if (binding.lifecycleState case final state?) {
      didChangeAppLifecycleState(state);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _clock.paused = state != AppLifecycleState.resumed;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ClockProvider(clock: _clock, child: widget.child);
}

class const _ClockProvider({
  required final AmbientClock clock,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(_ClockProvider oldWidget) => oldWidget.clock != clock;
}

/// Repeats an animation that runs for as long as Hermes works. It only draws a
/// frame when the [AmbientClock] of the [AmbientScope] moves on, and stands
/// still without one.
class const AmbientAnimation({
  required final Duration period,
  required final Widget Function(AnimationController phase) builder,

  /// Goes back to the start of the animation when false.
  final bool running = true,

  /// More than a few are only worth their battery for fast motion.
  final int framesPerSecond = 12,
  super.key,
}) extends StatefulWidget {
  @override
  State<AmbientAnimation> createState() => _AmbientAnimationState();
}

class _AmbientAnimationState()
    extends State<AmbientAnimation>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this);
  AmbientClock? _clock;

  void _sync() {
    final running = widget.running && !MediaQuery.disableAnimationsOf(context);
    if (!running) _phase.value = 0;
    final clock = running && TickerMode.valuesOf(context).enabled
        ? context.dependOnInheritedWidgetOfExactType<_ClockProvider>()?.clock
        : null;
    if (clock == _clock) return;
    _clock?.remove(_advance);
    _clock = clock?..add(_advance, framesPerSecond: widget.framesPerSecond);
  }

  void _advance(Duration elapsed) {
    final step = elapsed.inMicroseconds / widget.period.inMicroseconds;
    _phase.value = (_phase.value + step) % 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AmbientAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running) _sync();
  }

  @override
  void dispose() {
    _clock?.remove(_advance);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_phase);
}
