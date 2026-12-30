import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:flutter/services.dart';

final class const AndroidLocalNetwork(final MethodChannel _channel)
    implements LocalNetworkAccess {
  @override
  Future<bool> request(String host) => _ask('request', host);

  @override
  Future<bool> openSettings() => _ask('openSettings');

  Future<bool> _ask(String method, [String? host]) async {
    try {
      return await _channel.invokeMethod<bool>(method, host) ?? false;
    } on PlatformException {
      // Android can only ask while Apollo is on the screen.
      return true;
    }
  }
}
