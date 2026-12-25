import 'dart:async';

import 'package:apollo/live/domain/screen_share.dart';
import 'package:flutter/services.dart';

final class AndroidScreenShare implements ScreenShare {
  new(this._channel) {
    _channel.setMethodCallHandler(_receive);
  }

  final MethodChannel _channel;
  StreamController<ScreenShareEvent>? _shared;

  @override
  Stream<ScreenShareEvent> share() {
    final events = StreamController<ScreenShareEvent>();
    events
      ..onListen = () async {
        unawaited(_shared?.close());
        _shared = events;
        final refusal = await _start();
        if (_shared != events) return;
        if (refusal == null) {
          events.add(const ScreenShareStarted());
        } else {
          _finish(ScreenShareRefused(refusal));
        }
      }
      ..onCancel = () async {
        if (_shared != events) return;
        _shared = null;
        await _channel.invokeMethod<void>('stop');
      };
    return events.stream;
  }

  @override
  Future<ScreenLook?> look() async {
    final shared = _shared;
    if (shared == null) return null;
    final look = _look(await _channel.invokeMethod<Object>('look'));
    return _shared == shared ? look : null;
  }

  Future<ScreenShareRefusal?> _start() async {
    try {
      final reason = await _channel.invokeMethod<String>('start');
      if (reason == null) return null;
      return ScreenShareRefusal.values.asNameMap()[reason] ??
          ScreenShareRefusal.unavailable;
    } on MissingPluginException {
      return ScreenShareRefusal.unavailable;
    } on PlatformException {
      return ScreenShareRefusal.unavailable;
    }
  }

  Future<void> _receive(MethodCall call) async {
    switch (call.method) {
      case 'changed':
        _shared?.add(const ScreenChanged());
      case 'seen':
        if (_look(call.arguments) case final look?) _shared?.add(look);
      case 'ended':
        final isLocked = call.arguments == 'locked';
        _finish(
          ScreenShareEnded(
            isLocked ? ScreenShareEnding.locked : ScreenShareEnding.stopped,
          ),
        );
    }
  }

  void _finish(ScreenShareEvent last) {
    final events = _shared;
    _shared = null;
    events?.add(last);
    unawaited(events?.close());
  }
}

ScreenLook? _look(Object? answer) => switch (answer) {
  final Uint8List jpeg => ScreenPicture(jpeg),
  'blocked' => const ScreenUnseen(ScreenObstacle.blocked),
  'hidden' => const ScreenUnseen(ScreenObstacle.hidden),
  _ => null,
};
