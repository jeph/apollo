import 'package:apollo/desktop/domain/login_item.dart';
import 'package:flutter/services.dart';

final class const MethodChannelLoginItem(final MethodChannel _channel)
    implements LoginItem {
  @override
  Future<LoginItemState> state() => _ask('state');

  @override
  Future<LoginItemState> turn({required bool on}) async {
    try {
      return await _ask(on ? 'turnOn' : 'turnOff');
    } on PlatformException {
      throw const LoginItemFailure();
    }
  }

  @override
  Future<void> openSystemSettings() => _channel.invokeMethod('openSettings');

  Future<LoginItemState> _ask(String method) async => LoginItemState.values
      .byName((await _channel.invokeMethod<String>(method))!);
}
