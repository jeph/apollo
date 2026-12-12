import 'dart:async';

import 'package:apollo/app.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/notifications/data/push_destination.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/push_service.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/appearance_fakes.dart';
import '../support/chat_fakes.dart';
import '../support/chat_widget_helpers.dart';
import '../support/pairing_fakes.dart';

final class TestMessaging implements PushMessaging {
  final tokens = StreamController<String?>.broadcast();
  final taps = StreamController<String>.broadcast();
  bool enabled = true;
  int prompts = 0;
  int disabled = 0;
  String? token = 'fid/initial';
  Future<String?> initial = Future.value();

  @override
  Stream<String?> get registrations => tokens.stream;
  @override
  Stream<String> get opened => taps.stream;
  @override
  Future<String?> initialDestination() => initial;
  @override
  Future<bool> requestPermission() async {
    prompts++;
    return enabled;
  }

  @override
  Future<bool> isEnabled() async => enabled;
  @override
  Future<void> register() async {
    tokens.add(token);
  }

  @override
  Future<void> disable() async {
    disabled++;
  }

  Future<void> dispose() async {
    await taps.close();
    await tokens.close();
  }
}

void main() {
  group('Notification taps', () {
    test('should accept only a matching destination and known kind', () {
      String? route(String kind, Object? id) =>
          pushDestination({'kind': kind, 'conversation_id': id});
      for (final kind in [
        'reply',
        'waiting',
        'failure',
        'question_timeout',
        'approval_timeout',
      ]) {
        expect(route(kind, 'a.B-2_3'), 'a.B-2_3');
        for (final id in ['inbox', 'a..b', '東京', 'a' * 129, null, 123]) {
          expect(route(kind, id), isNull);
        }
      }
      expect(route('unknown', 'trip'), isNull);
      expect(route('inbox', 'trip'), isNull);
      expect(route('inbox', 'inbox'), 'inbox');
    });
  });

  group('Push registration', () {
    setUp(usePhoneSize);
    final gateway = buildTestPairedGateway();
    late TestMessaging messaging;
    late TestChatStack stack;
    late PushService push;
    String? saved;
    String? revoked;

    setUp(() async {
      stack = await TestChatStack.open();
      messaging = TestMessaging();
      saved = null;
      revoked = null;
    });

    tearDown(() async {
      push.detach();
      await stack.dispose();
      await messaging.dispose();
    });

    Future<void> launch(WidgetTester tester, {bool paired = true}) async {
      push = PushService(
        messaging: messaging,
        client: stack.gatewayClient,
        enabledDevice: paired ? gateway.deviceId : null,
        saveDevice: (id) async => saved = id,
        unregister: (old) async {
          revoked = old.deviceId;
          throw const ChatGatewayUnavailableException('offline');
        },
      );
      final pairing = PairingController(
        service: buildTestPairingService(),
        initialState: paired
            ? PairingReady(
                gateway: gateway,
                connectionStatus: GatewayConnectionStatus.connected,
              )
            : PairingSuccess(gateway),
      );
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      addTearDown(pairing.dispose);
      await tester.pumpWidget(
        ApolloApp(
          config: AppConfig.forEnvironment(
            AppEnvironment.dev,
            isReleaseMode: false,
          ),
          appInfoRepository: const FakeAppInfoRepository(
            AppInfo(title: 'Apollo', message: 'Hello'),
          ),
          appearanceController: appearance,
          pairingController: pairing,
          chatController: stack.controller,
          push: push,
        ),
      );
      await settleLiveStreams(tester);
      if (paired) return;
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String label) async {
      await launch(tester, paired: false);
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await settleLiveStreams(tester);
    }

    testWidgets('should skip without asking the OS for permission', (
      tester,
    ) async {
      await choose(tester, 'Not now');
      expect(find.text('Ask Hermes anything'), findsOneWidget);
      expect(messaging.prompts, 0);
      expect(saved, isNull);
      expect(stack.gatewayClient.pushTokens, isEmpty);
    });
    testWidgets('should enter chat without push after denial', (tester) async {
      messaging.enabled = false;
      await choose(tester, 'Allow notifications');
      expect(find.text('Ask Hermes anything'), findsOneWidget);
      expect(messaging.prompts, 1);
      expect(saved, isNull);
      expect(stack.gatewayClient.pushTokens, isEmpty);
    });
    testWidgets('should enable push for this device on consent', (
      tester,
    ) async {
      await choose(tester, 'Allow notifications');
      expect(saved, gateway.deviceId);
      expect(stack.gatewayClient.pushTokens, ['fid/initial']);
    });
    testWidgets('should send a rotated registration', (tester) async {
      await launch(tester);
      messaging.tokens.add('fid/rotated');
      await tester.pump();
      expect(stack.gatewayClient.pushTokens, ['fid/initial', 'fid/rotated']);
    });
    testWidgets('should restore registration on reconnect', (tester) async {
      await launch(tester);
      final client = stack.gatewayClient;
      client.pushTokens.clear();
      client
        ..emitConnectionState(ChatGatewayConnectionState.connecting)
        ..emitConnectionState(ChatGatewayConnectionState.connected);
      await settleLiveStreams(tester);
      expect(client.pushTokens.last, 'fid/initial');
    });
    testWidgets('should clear push when OS permission is withdrawn', (
      tester,
    ) async {
      await launch(tester);
      final client = stack.gatewayClient;
      messaging.enabled = false;
      await push.refresh();
      messaging.tokens.add('late');
      await tester.pump();
      expect(client.pushTokens.last, isNull);
      expect(messaging.disabled, 1);
    });
    testWidgets('should resume after restoring OS permission', (tester) async {
      messaging.enabled = false;
      await launch(tester);
      final client = stack.gatewayClient;
      messaging.enabled = true;
      await push.refresh();
      await tester.pump();
      expect(client.pushTokens.last, 'fid/initial');
    });
    testWidgets('should open the requested thread at launch', (tester) async {
      messaging.initial = Future.syncValue('trip');
      await launch(tester);
      expect(stack.controller.activeConversationId, 'trip');
    });
    testWidgets('should open Inbox over another route', (tester) async {
      await launch(tester);
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pumpAndSettle();
      messaging.taps.add('inbox');
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isTrue);
      await tester.binding.handlePopRoute();
      await settleLiveStreams(tester);
      expect(find.text('Ask Hermes anything'), findsOneWidget);
      expect(find.byTooltip('Conversations'), findsOneWidget);
    });
    testWidgets('should prefer a newer tap over a delayed launch', (
      tester,
    ) async {
      final initial = Completer<String?>();
      messaging.initial = initial.future;
      await launch(tester);
      messaging.taps.add('inbox');
      await settleLiveStreams(tester);
      initial.complete('stale');
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isTrue);
    });
    testWidgets('should ignore old callbacks after offline unpair', (
      tester,
    ) async {
      await launch(tester);
      stack.controller.openInbox();
      await push.forget(gateway);
      expect(revoked, gateway.deviceId);
      expect(messaging.disabled, 1);
      stack.gatewayClient.pushTokens.clear();
      push.attach(
        buildTestPairedGateway(deviceId: 'new'),
        stack.controller.openConversation,
      );
      messaging.tokens.add('late');
      messaging.taps.add('stale');
      await settleLiveStreams(tester);
      expect(stack.gatewayClient.pushTokens, isEmpty);
      expect(stack.controller.showingInbox, isTrue);
    });
  });
}
