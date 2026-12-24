import 'dart:async';

final class FakeTimers {
  final _timers = <_FakeTimer>[];
  Duration _now = Duration.zero;

  Timer start(Duration delay, void Function() callback) {
    final timer = _FakeTimer(_now + delay, callback);
    _timers.add(timer);
    return timer;
  }

  void elapse(Duration time) {
    _now += time;
    for (final timer in _timers.toList()) {
      if (timer.isActive && timer.due <= _now) timer.fire();
    }
  }
}

final class _FakeTimer implements Timer {
  new(this.due, this._callback);

  final Duration due;
  final void Function() _callback;

  @override
  bool isActive = true;

  @override
  int get tick => isActive ? 0 : 1;

  @override
  void cancel() => isActive = false;

  void fire() {
    isActive = false;
    _callback();
  }
}
