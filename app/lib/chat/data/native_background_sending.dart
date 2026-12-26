import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:flutter/services.dart';

final class const NativeBackgroundSending(final MethodChannel _channel)
    implements BackgroundSending {
  @override
  Future<void> start() => _channel.invokeMethod<void>('start');

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');
}
