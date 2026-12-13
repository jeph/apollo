import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/overlay/domain/bubble_platform.dart';
import 'package:flutter/services.dart';

final class AndroidBubbles implements BubblePlatform {
  const new(this._channel);

  final MethodChannel _channel;

  @override
  void listen({
    required void Function(bool) onVisibility,
    required void Function() onDisabled,
    required void Function(String?) onSelect,
    required void Function(String) onClose,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch ((call.method, call.arguments)) {
        case ('disabled', null):
          onDisabled();
        case ('visibility', final bool visible):
          onVisibility(visible);
        case ('select', null):
          onSelect(null);
        case ('select', final String id)
            when id.isEmpty || isValidConversationId(id):
          onSelect(id);
        case ('close', final String id) when isValidConversationId(id):
          onClose(id);
      }
    });
  }

  @override
  void stopListening() => _channel.setMethodCallHandler(null);

  @override
  Future<BubbleState> state() => _invoke('state');
  @override
  Future<BubbleState> enable() => _invoke('enable');
  @override
  Future<BubbleState> disable() => _invoke('disable');
  @override
  Future<BubbleState> dismiss() => _invoke('dismiss');

  @override
  Future<BubbleState> render({
    required int unread,
    required Map<String, String> threads,
    required BubblePanel? panel,
  }) {
    return _invoke('render', {
      'unread': unread,
      'threads': [
        for (final entry in threads.entries)
          {'id': entry.key, 'title': entry.value},
      ],
      if (panel != null) ...{
        'selected': panel.selected,
        'dark': panel.dark,
        'panelLeft': panel.bounds.left,
        'panelTop': panel.bounds.top,
        'panelWidth': panel.bounds.width,
        'panelHeight': panel.bounds.height,
        'scrim': panel.scrim,
      },
    });
  }

  Future<BubbleState> _invoke(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    try {
      final result = await _channel.invokeMethod<Object?>(method, args);
      if (result case {
        'enabled': final bool enabled,
        'expanded': final bool expanded,
      }) {
        return (enabled: enabled, expanded: enabled && expanded);
      }
      throw BubbleFailure.failed;
    } on MissingPluginException {
      throw BubbleFailure.unavailable;
    } on PlatformException catch (error) {
      throw error.code == 'unavailable'
          ? BubbleFailure.unavailable
          : BubbleFailure.failed;
    }
  }
}
