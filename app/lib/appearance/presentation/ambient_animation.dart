import 'dart:async';

import 'package:flutter/widgets.dart';

/// Moves every running [AmbientAnimation] on in the same frame.
final class AmbientClock extends ChangeNotifier {
  static const step = Duration(
    microseconds: Duration.microsecondsPerSecond ~/ 12,
  );

  Timer? _timer;
  bool _paused = false;

  bool get paused => _paused;

  set paused(bool value) {
    _paused = value;
    _sync();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _sync();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sync() {
    if (hasListeners && !_paused) {
      _timer ??= Timer.periodic(step, (_) => notifyListeners());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }
}

/// Runs the [AmbientAnimation]s below it while the app has the focus.
class AmbientScope extends StatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  State<AmbientScope> createState() => _AmbientScopeState();
}

class _AmbientScopeState extends State<AmbientScope>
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

class _ClockProvider extends InheritedWidget {
  const new({required this.clock, required super.child});

  final AmbientClock clock;

  @override
  bool updateShouldNotify(_ClockProvider oldWidget) => oldWidget.clock != clock;
}

/// Repeats an animation that runs for as long as Hermes works. It only draws a
/// frame when the [AmbientClock] of the [AmbientScope] moves on, and stands
/// still without one.
class AmbientAnimation extends StatefulWidget {
  const new({
    required this.period,
    required this.builder,
    this.running = true,
    super.key,
  });

  final Duration period;

  /// Goes back to the start of the animation when false.
  final bool running;
  final Widget Function(AnimationController phase) builder;

  @override
  State<AmbientAnimation> createState() => _AmbientAnimationState();
}

class _AmbientAnimationState extends State<AmbientAnimation>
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
    _clock?.removeListener(_advance);
    _clock = clock?..addListener(_advance);
  }

  void _advance() {
    final step =
        AmbientClock.step.inMicroseconds / widget.period.inMicroseconds;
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
    _clock?.removeListener(_advance);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_phase);
}
