import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/overlay/domain/bubble_platform.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

Future<void> recordBubbleNotification(String id) async {
  final preferences = SharedPreferencesAsync(
    options: const SharedPreferencesAsyncAndroidOptions(
      backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
      originalSharedPreferencesOptions: AndroidSharedPreferencesStoreOptions(
        fileName: 'apollo.bubbles',
      ),
    ),
  );
  if (await preferences.getBool('enabled') == true) {
    await preferences.setBool('reply.$id', true);
  }
}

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
    required BubbleUnread unread,
    required Map<String, BubbleThread> threads,
    required BubblePanel panel,
  }) {
    return _invoke('render', {
      'inboxUnread': unread.inbox,
      'unreadChats': unread.chats,
      if (unread.synced) 'synced': true,
      if (unread.reading != null) 'reading': unread.reading,
      'threads': [
        for (final entry in threads.entries)
          {
            'id': entry.key,
            'title': entry.value.title,
            'emoji': entry.value.emoji,
            'color': entry.value.color,
            if (entry.value.status != BubbleStatus.idle)
              'status': entry.value.status.name,
          },
      ],
      'selected': panel.selected,
      'collapseTarget': ?panel.collapseTarget,
      'dark': panel.dark,
      'scrim': panel.scrim,
      if (panel.bounds case final bounds?) ...{
        'panelLeft': bounds.left,
        'panelTop': bounds.top,
        'panelWidth': bounds.width,
        'panelHeight': bounds.height,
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
