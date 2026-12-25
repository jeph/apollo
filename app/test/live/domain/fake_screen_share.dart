import 'dart:async';

import 'package:apollo/live/domain/screen_share.dart';

final class FakeScreenShare implements ScreenShare {
  StreamController<ScreenShareEvent>? _events;
  int asks = 0;

  /// What [look] returns while the screen is shared.
  Future<ScreenLook?> Function() onLook = () async => null;

  bool get isShared => _events != null;

  void emit(ScreenShareEvent event) {
    final events = _events!..add(event);
    if (event is ScreenShareRefused || event is ScreenShareEnded) {
      _events = null;
      unawaited(events.close());
    }
  }

  @override
  Stream<ScreenShareEvent> share() {
    asks++;
    final events = StreamController<ScreenShareEvent>(sync: true);
    events.onCancel = () {
      if (_events == events) _events = null;
    };
    return (_events = events).stream;
  }

  @override
  Future<ScreenLook?> look() async => isShared ? await onLook() : null;
}
