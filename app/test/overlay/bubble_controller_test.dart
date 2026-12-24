import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/overlay/data/android_bubbles.dart';
import 'package:apollo/overlay/domain/bubble_platform.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/appearance_fakes.dart';
import '../support/pairing_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BubbleController', () {
    const channel = MethodChannel('apollo/bubbles');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late BubbleController controller;
    late bool enabled;
    late bool expanded;
    late bool permitted;
    late bool permissionRequested;
    late List<Map<Object?, Object?>> renders;

    Future<void> event(String name, Object? value) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(name, value)),
        null,
      );
    }

    Future<void> resume(WidgetTester tester) async {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }

    setUp(() {
      enabled = false;
      expanded = false;
      permitted = false;
      permissionRequested = false;
      renders = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'enable':
            enabled = permitted;
            permissionRequested = !permitted;
          case 'disable':
            enabled = false;
            expanded = false;
          case 'dismiss':
            expanded = false;
          case 'render':
            renders.add(call.arguments as Map<Object?, Object?>);
        }
        return {'enabled': enabled && permitted, 'expanded': expanded};
      });
      controller = BubbleController(const AndroidBubbles(channel));
    });

    tearDown(() {
      controller.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('should restore the panel on a cold launch from the bubble', () async {
      permitted = enabled = expanded = true;

      await controller.initialize();

      expect(controller.enabled, isTrue);
      expect(controller.expanded, isTrue);
    });

    testWidgets('should stay off if Android overlay access is denied', (
      tester,
    ) async {
      await controller.initialize();
      final changes = <bool>[];
      controller.addListener(() => changes.add(controller.enabled));

      await controller.enable();
      await resume(tester);

      expect(permissionRequested, isTrue);
      expect(changes, isEmpty);
      expect((controller.enabled, controller.expanded), (false, false));
    });

    testWidgets('should reflect permission grants and revocation in Settings', (
      tester,
    ) async {
      await controller.initialize();
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: SettingsScreen(
            appearanceController: appearance,
            gateway: buildTestPairedGateway(),
            connection: const ChatConnectionSnapshot.connected(),
            onCheckConnection: () => fail('Unexpected connection check'),
            onPairDifferentGateway: () => fail('Unexpected pairing'),
            onUnpair: () => fail('Unexpected unpair'),
            bubbles: controller,
          ),
        ),
      );
      final toggle = find.byType(ApolloSwitch);
      await tester.ensureVisible(toggle);
      expect(find.textContaining('Display over other apps'), findsOneWidget);
      await tester.tap(toggle);
      await tester.pump();
      expect(permissionRequested, isTrue);
      expect(tester.widget<ApolloSwitch>(toggle).value, isFalse);

      permitted = enabled = true;
      await resume(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<ApolloSwitch>(toggle).value, isTrue);

      permitted = false;
      await resume(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<ApolloSwitch>(toggle).value, isFalse);
    });

    test('should stay off and explain unavailable settings', () async {
      await controller.initialize();
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'unavailable');
      });

      await controller.enable();

      expect(controller.enabled, isFalse);
      expect(controller.error, contains('unavailable'));
    });

    test('should distinguish all three targets on a warm launch', () async {
      enabled = permitted = true;
      await controller.initialize();
      final selected = <String?>[];
      final closed = <String>[];
      final selections = controller.selections.listen(selected.add);
      final closures = controller.closures.listen(closed.add);
      addTearDown(selections.cancel);
      addTearDown(closures.cancel);

      await event('visibility', true);
      await event('select', '');
      await event('select', null);
      await event('select', 'chat-7');
      await event('close', '');
      await event('close', 'chat-7');

      expect(controller.expanded, isTrue);
      expect(selected, <String?>['', null, 'chat-7']);
      expect(closed, ['chat-7']);
    });

    test(
      'should keep collapsed thread faces current until dismissed',
      () async {
        permitted = true;
        await controller.initialize();
        await controller.enable();
        Future<void> badge(int unread, String title) => controller.render(
          threads: {
            'chat-7': (
              title: title,
              emoji: '🗓️',
              color: 0xFFFFD4B5,
              status: BubbleStatus.idle,
            ),
          },
          selected: 'chat-7',
          collapseTarget: null,
          unread: (
            inbox: unread,
            chats: const [],
            reading: null,
            synced: false,
          ),
          dark: true,
          scrim: 0x6B4C4F69,
          bounds: null,
        );

        await badge(2, 'Plan');
        await badge(2, 'Revised plan');
        await badge(0, 'Revised plan');
        await event('disabled', null);
        await badge(4, 'Plan');

        const thread = {'id': 'chat-7', 'emoji': '🗓️', 'color': 0xFFFFD4B5};
        const frame = {
          'unreadChats': <String>[],
          'selected': 'chat-7',
          'dark': true,
          'scrim': 0x6B4C4F69,
        };
        expect(controller.enabled, isFalse);
        expect(renders, [
          {
            ...frame,
            'inboxUnread': 2,
            'threads': [
              {...thread, 'title': 'Plan'},
            ],
          },
          {
            ...frame,
            'inboxUnread': 2,
            'threads': [
              {...thread, 'title': 'Revised plan'},
            ],
          },
          {
            ...frame,
            'inboxUnread': 0,
            'threads': [
              {...thread, 'title': 'Revised plan'},
            ],
          },
        ]);
      },
    );

    test('should preserve thread order when reusing a map', () async {
      permitted = enabled = expanded = true;
      await controller.initialize();
      const first = (
        title: 'One',
        emoji: '🍎',
        color: 0xFFFFC7D6,
        status: BubbleStatus.idle,
      );
      final threads = {
        'first': first,
        'second': (
          title: 'Two',
          emoji: '🍐',
          color: 0xFFD1EBB6,
          status: BubbleStatus.idle,
        ),
      };
      Future<void> render() => controller.render(
        threads: threads,
        selected: '',
        collapseTarget: null,
        unread: (inbox: 0, chats: const [], reading: null, synced: false),
        dark: false,
        scrim: 0x6B4C4F69,
        bounds: (left: 16, top: 640, width: 1440, height: 900),
      );

      await render();
      threads
        ..remove('first')
        ..['first'] = first;
      await render();

      expect(renders.last['threads'], [
        {'id': 'second', 'title': 'Two', 'emoji': '🍐', 'color': 0xFFD1EBB6},
        {'id': 'first', 'title': 'One', 'emoji': '🍎', 'color': 0xFFFFC7D6},
      ]);
    });

    test(
      'should move a dot between chats even if the total stays the same',
      () async {
        permitted = enabled = expanded = true;
        await controller.initialize();
        Future<void> show(
          BubbleStatus one,
          BubbleStatus two,
        ) => controller.render(
          threads: {
            'a': (title: 'Train', emoji: '🚆', color: 0xFFBCD9FF, status: one),
            'b': (title: 'Cycle', emoji: '🚲', color: 0xFFB7EAD8, status: two),
          },
          selected: '',
          collapseTarget: null,
          unread: (inbox: 1, chats: const [], reading: null, synced: false),
          dark: true,
          scrim: 0xA811111B,
          bounds: (left: 0, top: 88, width: 400, height: 720),
        );

        await show(BubbleStatus.working, BubbleStatus.unread);
        await show(BubbleStatus.unread, BubbleStatus.idle);

        const train = {
          'id': 'a',
          'title': 'Train',
          'emoji': '🚆',
          'color': 0xFFBCD9FF,
        };
        const cycle = {
          'id': 'b',
          'title': 'Cycle',
          'emoji': '🚲',
          'color': 0xFFB7EAD8,
        };
        expect(renders.map((frame) => frame['threads']), [
          [
            {...train, 'status': 'working'},
            {...cycle, 'status': 'unread'},
          ],
          [
            {...train, 'status': 'unread'},
            cycle,
          ],
        ]);
      },
    );

    test('should redraw an unchanged strip after dismissal', () async {
      permitted = enabled = expanded = true;
      await controller.initialize();
      Future<void> render() => controller.render(
        threads: {
          'chat-7': (
            title: 'Zürich',
            emoji: '🏔️',
            color: 0xFFB5E6F3,
            status: BubbleStatus.idle,
          ),
          'chat-2': (
            title: '東京',
            emoji: '🗼',
            color: 0xFFF4C9ED,
            status: BubbleStatus.idle,
          ),
        },
        selected: 'chat-2',
        collapseTarget: 'chat-2',
        unread: (
          inbox: 2,
          chats: const ['chat-7'],
          reading: 'chat-2',
          synced: true,
        ),
        dark: true,
        scrim: 0xA811111B,
        bounds: (left: 24, top: 1054, width: 1032, height: 840),
      );
      const frame = {
        'threads': [
          {
            'id': 'chat-7',
            'title': 'Zürich',
            'emoji': '🏔️',
            'color': 0xFFB5E6F3,
          },
          {'id': 'chat-2', 'title': '東京', 'emoji': '🗼', 'color': 0xFFF4C9ED},
        ],
        'selected': 'chat-2',
        'collapseTarget': 'chat-2',
        'inboxUnread': 2,
        'unreadChats': ['chat-7'],
        'reading': 'chat-2',
        'synced': true,
        'dark': true,
        'panelLeft': 24,
        'panelTop': 1054,
        'panelWidth': 1032,
        'panelHeight': 840,
        'scrim': 0xA811111B,
      };

      await render();
      await render();
      await controller.dismiss();
      expect((controller.enabled, controller.expanded), (true, false));
      expanded = true;
      await event('visibility', true);
      await render();

      expect(renders, [frame, frame]);
    });
  });
}
