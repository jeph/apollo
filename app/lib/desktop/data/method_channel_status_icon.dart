import 'dart:async';

import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:apollo/live/data/live_wording.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/pilot/data/pilot_controls_rules.dart';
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
  Future<void> show({required CallKind? call}) {
    final isOn = switch (call) {
      CallKind.live => liveIsOn,
      CallKind.pilot => pilotWording.isOn,
      null => null,
    };
    return _channel.invokeMethod('show', {
      'label': call?.label ?? '',
      'description': [_appName, ?isOn].join(', '),
      // An entry without an id only tells something, and an empty one is a
      // line.
      'menu': [
        if (call != null) ...[
          {'title': isOn},
          _entry(.hangUp, call == .pilot ? pilotWording.stop : 'Hang Up'),
          const <String, String>{},
        ],
        _entry(.openAssistant, 'Open Assistant'),
        _entry(.openApp, 'Open $_appName'),
        _entry(.quit, 'Quit $_appName'),
      ],
    });
  }

  Map<String, String> _entry(StatusIconChoice choice, String title) => {
    'id': choice.name,
    'title': title,
  };

  @override
  Future<void> hide() => _channel.invokeMethod('hide');
}
