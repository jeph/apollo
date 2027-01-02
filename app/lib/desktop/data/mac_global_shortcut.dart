import 'dart:async';

import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:flutter/services.dart';

final class MacGlobalShortcut(final MethodChannel _channel)
    implements GlobalShortcut {
  this {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'pressed') throw MissingPluginException();
      _presses.add(null);
    });
  }

  static final Map<int, int> _keyCodes = {
    for (final MapEntry(key: code, value: key) in kMacOsToPhysicalKey.entries)
      key.usbHidUsage: code,
  };

  final _presses = StreamController<void>.broadcast(sync: true);

  @override
  Stream<void> get presses => _presses.stream;

  @override
  Future<bool> claim(KeyCombination keys) async {
    final keyCode = _keyCodes[keys.key];
    if (keyCode == null) {
      await release();
      return false;
    }
    return (await _channel.invokeMethod<bool>('claim', {
      'keyCode': keyCode,
      'control': keys.control,
      'option': keys.alt,
      'shift': keys.shift,
      'command': keys.meta,
    }))!;
  }

  @override
  Future<void> release() => _channel.invokeMethod('release');
}
