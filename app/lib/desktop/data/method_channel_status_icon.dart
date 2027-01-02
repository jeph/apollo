import 'dart:async';

import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:flutter/services.dart';

final class MethodChannelStatusIcon(
  final MethodChannel _channel, {
  required final String _appName,
}) implements StatusIcon {
  this {
    _channel.setMethodCallHandler((call) async {
      switch ((call.method, call.arguments)) {
        case ('chosen', final String choice):
          _choices.add(StatusIconChoice.values.byName(choice));
        default:
          throw MissingPluginException();
      }
    });
  }

  final _choices = StreamController<StatusIconChoice>.broadcast(sync: true);

  @override
  Stream<StatusIconChoice> get choices => _choices.stream;

  @override
  Future<void> show() => _channel.invokeMethod('show', {
    'name': _appName,
    'choices': [
      for (final choice in StatusIconChoice.values)
        {
          'id': choice.name,
          'title': switch (choice) {
            StatusIconChoice.openAssistant => 'Open Assistant',
            StatusIconChoice.openApp => 'Open $_appName',
            StatusIconChoice.quit => 'Quit $_appName',
          },
        },
    ],
  });

  @override
  Future<void> hide() => _channel.invokeMethod('hide');
}
