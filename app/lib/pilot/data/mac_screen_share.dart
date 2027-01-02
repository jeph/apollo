import 'dart:async';

import 'package:apollo/pilot/data/pilot_rules.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:flutter/services.dart';

final class MacScreenShare(
  final MethodChannel _channel, {

  /// The track needs it.
  required final Future<void> Function() _prepareWebRtc,
}) implements ScreenShare {
  this {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'ended') _ends.add(_failure(call.arguments));
    });
  }

  int _stops = 0;
  final _ends = StreamController<ScreenShareFailure>.broadcast(sync: true);

  @override
  Stream<ScreenShareFailure> get ends => _ends.stream;

  @override
  Future<PictureSize> sizeOf(String display) async =>
      switch (await _invoke('size', display)) {
        {'width': final int width, 'height': final int height} => (
          width: width,
          height: height,
        ),
        _ => throw ScreenShareFailure.failed,
      };

  @override
  Future<String> start(String display, PictureSize size) async {
    final stops = _stops;
    await _prepareWebRtc();
    if (stops != _stops) throw ScreenShareFailure.failed;
    final (:shortestGap, :repeatAfter, :reaction) = readSendTimes();
    final track = await _invoke('start', {
      'display': display,
      'width': size.width,
      'height': size.height,
      'shortestGap': shortestGap,
      'repeatAfter': repeatAfter,
      'reaction': reaction,
    });
    return track! as String;
  }

  @override
  Future<void> sendSoon() => _invoke('sendSoon');

  @override
  Future<void> stop() {
    _stops++;
    return _invoke('stop');
  }

  Future<Object?> _invoke(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, argument);
    } on PlatformException catch (error) {
      throw _failure(error.code);
    }
  }
}

ScreenShareFailure _failure(Object? code) =>
    ScreenShareFailure.values.asNameMap()[code] ?? ScreenShareFailure.failed;
