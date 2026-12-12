import 'dart:async';

import 'package:apollo/chat/domain/chat_ports.dart';

final class _DartChatTimerHandle implements ChatTimerHandle {
  const new(this._timer);

  final Timer _timer;

  @override
  void cancel() {
    _timer.cancel();
  }
}

final class DartChatDelayScheduler implements ChatDelayScheduler {
  const new();

  @override
  ChatTimerHandle schedule(Duration delay, void Function() callback) {
    return _DartChatTimerHandle(Timer(delay, callback));
  }
}
