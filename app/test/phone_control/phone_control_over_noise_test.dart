import 'dart:async';

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/phone_control/data/android_phone_control.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;

import '../support/appearance_fakes.dart';
import '../support/assistant_fakes.dart';
import '../support/chat_fakes.dart';
import '../support/live_fakes.dart';
import '../support/noise_rpc_server.dart';
import '../support/phone_control_fakes.dart';

typedef _Json = Map<String, Object?>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phone control from Hermes to Android', () {
    const channel = MethodChannel('apollo/control');
    late List<Object?> performed;
    late List<Object?> reports;
    late List<Object?> screens;
    late Object? Function() onPerform;
    late json_rpc_2.Peer hermes;
    late Completer<void> answered;

    Object? android(MethodCall call) => switch (call.method) {
      'state' => {'enabled': true},
      'perform' => _record(performed, call.arguments, onPerform),
      'describe' => {'app': 'Clock', 'elements': '[1] button "Add alarm"'},
      _ => null,
    };

    void answer(List<Object?> answers, json_rpc_2.Parameters params) {
      answers.add(params.value);
      answered.complete();
      answered = Completer();
    }

    void serve(json_rpc_2.Peer peer) {
      hermes = peer;
      peer
        ..registerMethod(
          'sync',
          (json_rpc_2.Parameters _) => {
            'conversations': <Object>[],
            'prompts': <Object>[],
            ...emptySyncMetadata,
            'inbox': <Object>[],
          },
        )
        ..registerMethod(
          'commands',
          (json_rpc_2.Parameters _) => {'commands': <Object>[]},
        )
        ..registerMethod('visibility', (json_rpc_2.Parameters _) {})
        ..registerMethod('send', (json_rpc_2.Parameters params) {
          scheduleMicrotask(() {
            final question = {
              'conversation_id': params['conversation_id'].asString,
              'client_message_id': params['client_message_id'].asString,
              'timestamp_ms': 1700000000000,
            };
            peer
              ..sendNotification('message', {
                ...question,
                'role': 'user',
                'content': params['text'].asString,
                'message_id': 1,
              })
              ..sendNotification('turn', {...question, 'status': 'started'});
          });
          return {
            'conversation_id': params['conversation_id'].asString,
            'client_message_id': params['client_message_id'].asString,
            'deduplicated': false,
          };
        })
        ..registerMethod('report_phone_action', (json_rpc_2.Parameters params) {
          answer(reports, params);
          return {'accepted': true};
        })
        ..registerMethod('share_screen', (json_rpc_2.Parameters params) {
          answer(screens, params);
          return {'accepted': true};
        });
    }

    setUp(() async {
      performed = [];
      reports = [];
      screens = [];
      answered = Completer();
      onPerform = () => {
        'app': 'Clock',
        'target': null,
        'elements': '[1] button "OK"',
      };
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (call) async => android(call));
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final connection = await connectChat(serve);
      final stack = await TestChatStack.open(gateway: connection.client);
      final platform = FakeAssistantPlatform();
      final assistant = AssistantController(
        createChat: stack.controller.createView,
        platform: platform,
        preferences: MemoryAssistantPreferencesRepository(),
        isPaired: () => true,
        shelf: await ChatShelf.load(MemoryChatShelfRepository()),
        lastView: await LastAssistantView.load(MemoryAssistantViewRepository()),
        appearance: AppearanceController(
          repository: MemoryAppearanceRepository(),
        ),
        phoneControl: AndroidPhoneControl(channel),
        phoneControlPreferences: MemoryPhoneControlPreferencesRepository(
          enabled: true,
        ),
        live: await idleLive(platform, stack.service),
      );
      addTearDown(() async {
        assistant.dispose();
        await pumpEventQueue();
        await stack.dispose();
      });
      await assistant.initialize();
      await stack.service.connect(connection.target);
      platform.emit(const AssistantOpened(resume: false));
      await pumpEventQueue();
      final working = Completer<void>();
      assistant.addListener(() {
        if (!assistant.chat.isActiveConversationWorking) return;
        if (!working.isCompleted) working.complete();
      });
      expect(await assistant.submit('Set an alarm'), isTrue);
      await working.future;
    });

    Future<void> request(String event, _Json params) async {
      final done = answered.future;
      hermes.sendNotification(event, {
        'request_id': 'request-1',
        'conversation_id': 'conv-1',
        ...params,
      });
      await done;
    }

    Future<void> act(_Json action) =>
        request('phone_action', {'action': action});

    for (final (wire, arguments) in <(_Json, _Json)>[
      (
        {'kind': 'open_app', 'app': 'Café 🚀'},
        {'kind': 'open_app', 'app': 'Café 🚀'},
      ),
      (
        {'kind': 'open_link', 'link': 'geo:0,0?q=Lisboa'},
        {'kind': 'open_link', 'link': 'geo:0,0?q=Lisboa'},
      ),
      (
        {'kind': 'tap', 'element': 4},
        {'kind': 'tap', 'element': 4, 'gesture': 'tap'},
      ),
      (
        {'kind': 'tap', 'x': 3, 'y': 5, 'gesture': 'long_press'},
        {'kind': 'tap', 'x': 3, 'y': 5, 'gesture': 'long_press'},
      ),
      (
        {'kind': 'tap', 'element': 4, 'gesture': 'double_tap'},
        {'kind': 'tap', 'element': 4, 'gesture': 'double_tap'},
      ),
      (
        {'kind': 'type', 'text': 'olá'},
        {'kind': 'type', 'text': 'olá', 'replace': false, 'submit': false},
      ),
      (
        {
          'kind': 'type',
          'text': '',
          'element': 7,
          'replace': true,
          'submit': true,
        },
        {
          'kind': 'type',
          'text': '',
          'element': 7,
          'replace': true,
          'submit': true,
        },
      ),
      for (final direction in ['up', 'down', 'left', 'right'])
        (
          {'kind': 'scroll', 'direction': direction},
          {'kind': 'scroll', 'direction': direction},
        ),
      (
        {'kind': 'scroll', 'direction': 'down', 'element': 2},
        {'kind': 'scroll', 'direction': 'down', 'element': 2},
      ),
      (
        {'kind': 'swipe', 'x': 1, 'y': 2, 'to_x': 3, 'to_y': 4},
        {'kind': 'swipe', 'x': 1, 'y': 2, 'toX': 3, 'toY': 4, 'hold': false},
      ),
      (
        {'kind': 'swipe', 'x': 1, 'y': 2, 'to_x': 3, 'to_y': 4, 'hold': true},
        {'kind': 'swipe', 'x': 1, 'y': 2, 'toX': 3, 'toY': 4, 'hold': true},
      ),
      for (final key in [
        'back',
        'home',
        'recents',
        'enter',
        'notifications',
        'quick_settings',
      ])
        ({'kind': 'press_key', 'key': key}, {'kind': 'press_key', 'key': key}),
      (
        {'kind': 'perform', 'element': 9, 'name': 'Archive'},
        {'kind': 'perform', 'element': 9, 'name': 'Archive'},
      ),
      (
        {'kind': 'perform', 'element': 9, 'name': 'Set', 'value': '0.5'},
        {'kind': 'perform', 'element': 9, 'name': 'Set', 'value': '0.5'},
      ),
    ]) {
      test('should carry $wire', () async {
        onPerform = () => {
          'app': 'Clock',
          'target': 'Add alarm',
          'elements': '[2] button "Save"',
        };

        await act(wire);

        expect(performed, [
          {'task': 'msg-1', ...arguments},
        ]);
        expect(reports, [
          {
            'request_id': 'request-1',
            'app': 'Clock',
            'target': 'Add alarm',
            'elements': '[2] button "Save"',
          },
        ]);
      });
    }

    for (final error in [
      'closed',
      'stopped',
      'off',
      'expired',
      'forbidden',
      'stale',
      'not_found',
      'failed',
      'interrupted',
    ]) {
      test('should report $error with the screen it left', () async {
        onPerform = () => throw PlatformException(
          code: error,
          details: {
            'app': 'Clock',
            'elements': '[3] button "Undo"',
            'detail': 'Close matches: Alarm',
          },
        );

        await act({'kind': 'press_key', 'key': 'back'});

        expect(reports, [
          {
            'request_id': 'request-1',
            'error': error,
            'app': 'Clock',
            'elements': '[3] button "Undo"',
            'detail': 'Close matches: Alarm',
          },
        ]);
      });
    }

    test('should leave out what Android does not know', () async {
      onPerform = () => throw PlatformException(code: 'forbidden');

      await act({'kind': 'press_key', 'key': 'back'});

      expect(reports, [
        {'request_id': 'request-1', 'error': 'forbidden'},
      ]);
    });

    for (final action in <Object?>[
      {'kind': 'tap'},
      {'kind': 'tap', 'x': 3},
      {'kind': 'tap', 'element': 4, 'x': 3, 'y': 5},
      {'kind': 'tap', 'element': 'four'},
      {'kind': 'open_app'},
      {'kind': 'open_link'},
      {'kind': 'type', 'element': 4},
      {'kind': 'scroll'},
      {'kind': 'scroll', 'direction': 'sideways'},
      {'kind': 'swipe', 'x': 1, 'y': 2, 'to_x': 3},
      {'kind': 'press_key'},
      {'kind': 'perform', 'element': 4},
      {'kind': 'teleport'},
      null,
    ]) {
      test('should refuse the malformed $action', () async {
        await request('phone_action', {'action': action});

        expect(performed, isEmpty);
        expect(reports, [
          {
            'request_id': 'request-1',
            'error': 'failed',
            'detail': 'Apollo can’t read this action.',
          },
        ]);
      });
    }

    test('should shorten what Hermes would reject, between '
        'characters', () async {
      onPerform = () => {
        'app': 'Clock',
        'target': 'a${'🚀' * 200}',
        'elements': '[1] text "${'🚀' * 300}"',
      };
      await act({'kind': 'press_key', 'key': 'back'});
      onPerform = () => throw PlatformException(
        code: 'failed',
        details: {'detail': 'é' * 501},
      );
      await act({'kind': 'press_key', 'key': 'back'});

      expect(reports, [
        {
          'request_id': 'request-1',
          'app': 'Clock',
          'target': 'a${'🚀' * 199}',
          'elements': '[1] text "${'🚀' * 300}"',
        },
        {'request_id': 'request-1', 'error': 'failed', 'detail': 'é' * 500},
      ]);
    });

    test('should send the elements Hermes asks for', () async {
      await request('screen_request', {'picture': false, 'elements': true});
      await request('screen_request', {'elements': true});
      await request('screen_request', {});

      expect(screens, [
        {
          'request_id': 'request-1',
          'app': 'Clock',
          'elements': '[1] button "Add alarm"',
        },
        {
          'request_id': 'request-1',
          'app': 'Chrome',
          'data': [1],
          'elements': '[1] button "Add alarm"',
        },
        {
          'request_id': 'request-1',
          'app': 'Chrome',
          'data': [1],
        },
      ]);
    });
  });
}

Object? _record(
  List<Object?> calls,
  Object? arguments,
  Object? Function() reply,
) {
  calls.add(arguments);
  return reply();
}
