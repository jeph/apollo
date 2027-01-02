import 'dart:async';

import 'package:apollo/app.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_settings_screen.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/overlay/data/android_bubbles.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/updates/data/native_updates.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/android_control_fakes.dart';
import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';
import '../../support/pairing_fakes.dart';

Widget _buildApp({
  required PairingController pairingController,
  required TestChatStack chatStack,
  UpdatePlatform? updates,
  AssistantController? assistant,
  AssistantSettingsPorts? assistantSettings,
  BubbleController? bubbles,
  ValueChanged<String>? Function(ValueChanged<String> onDetect)? onScannerMount,
}) {
  final config = AppConfig.forEnvironment(
    AppEnvironment.dev,
    isReleaseMode: false,
  );
  final appearanceController = AppearanceController(
    repository: MemoryAppearanceRepository(),
  );

  return ApolloApp(
    config: config,
    appearanceController: appearanceController,
    pairingController: pairingController,
    chatController: chatStack.controller,
    updates: updates,
    bubbles: bubbles,
    assistant: assistantSettings,
    assistantController: assistant,
    scannerViewBuilder: (context, onDetect) {
      onScannerMount?.call(onDetect);
      return Center(
        child: ElevatedButton(
          onPressed: () {},
          child: const Text('Mock Camera'),
        ),
      );
    },
  );
}

void main() {
  group('Pairing UI flow', () {
    late TestChatStack chatStack;

    setUp(() async {
      chatStack = await TestChatStack.open();
    });

    testWidgets('should announce a background update on resume and keep the '
        'Settings reminder after viewing it', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const channel = MethodChannel('apollo/updates');
      final messenger = tester.binding.defaultBinaryMessenger;
      final status = <String, Object?>{
        'installed': '1.0.0',
        'checks': true,
        'downloads': false,
        'allowed': false,
        'checking': false,
        'phase': 'idle',
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        final report = {...status};
        status
          ..remove('announce')
          ..remove('open');
        return report;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> changed() async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('changed')),
          null,
        );
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        _buildApp(
          pairingController: PairingController(
            service: buildTestPairingService(),
          ),
          chatStack: chatStack,
          updates: const NativeUpdates(channel),
        ),
      );
      await tester.pumpAndSettle();
      final settings = find.byIcon(Icons.tune_rounded);
      final position = tester.getRect(settings);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      status.addAll({'version': '1.2.0', 'announce': true});
      await changed();
      final message = find.text('Apollo 1.2.0 is available.');
      expect(message, findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(message, findsOneWidget);
      expect(tester.getRect(settings), position);
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.text('Update now'), findsOneWidget);
      status['open'] = true;
      await changed();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      await tester.tap(find.byTooltip('Settings, update available'));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsOneWidget);
      expect(find.byType(Badge), findsOneWidget);

      status.remove('version');
      await changed();
      expect(find.byType(Badge), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(tester.getRect(settings), position);
    });

    testWidgets('should send the assistant to the app and forget its chats '
        'once Hermes unpairs it', (tester) async {
      await tester.runAsync(() async {
        await chatStack.db.saveConversation(
          Conversation(id: 'trip', updatedAt: DateTime.utc(2026)),
        );
        await pumpEventQueue();
      });
      final removed = MemoryChatShelfRepository()
        ..stored = {'trip': DateTime.utc(2026)};
      final pairing = PairingController(
        initialState: PairingReady(buildTestPairedGateway()),
        service: buildTestPairingService(),
      );
      final platform = FakeAssistantPlatform();
      final assistant = AssistantController(
        createChat: chatStack.controller.createView,
        platform: platform,
        preferences: MemoryAssistantPreferencesRepository(),
        isPaired: () => pairing.state is PairingReady,
        shelf: await ChatShelf.load(removed, now: chatStack.clock.now),
        lastView: await LastAssistantView.load(MemoryAssistantViewRepository()),
        appearance: AppearanceController(
          repository: MemoryAppearanceRepository(),
        ),
        androidControl: (
          platform: FakeAndroidControl(),
          preferences: MemoryAndroidControlPreferencesRepository(),
        ),
        live: await idleLive(platform, chatStack.service),
        callKinds: CallKind.values,
        autoDismiss: await memoryAutoDismiss(),
        startTimer: Timer.new,
      );
      addTearDown(assistant.dispose);
      await assistant.initialize();
      final bubble = MemoryAssistantBubbleRepository();
      final bubbles = BubbleController(
        const AndroidBubbles(MethodChannel('apollo/bubbles')),
      );
      addTearDown(bubbles.dispose);
      await tester.pumpWidget(
        _buildApp(
          pairingController: pairing,
          chatStack: chatStack,
          assistant: assistant,
          assistantSettings: (
            platform: platform,
            preferences: MemoryAssistantPreferencesRepository(),
            bubble: bubble,
            autoDismiss: await memoryAutoDismiss(),
            desktop: null,
            live: await memoryLiveSettings(),
            androidControl: (
              platform: FakeAndroidControl(),
              preferences: MemoryAndroidControlPreferencesRepository(),
            ),
          ),
          bubbles: bubbles,
        ),
      );
      platform.emit(const AssistantOpened(resume: false));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(platform.appOpenings, 0);
      expect(bubble.hasChats, isTrue);

      // Hermes may do this while Apollo is in the background, without frames.
      chatStack.gatewayClient
        ..connectError = const ChatUnauthorizedException('revoked')
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await tester.runAsync(pumpEventQueue);
      chatStack.delayScheduler.fireNext();
      await tester.runAsync(pumpEventQueue);
      expect(pairing.state, isA<PairingRevoked>());
      expect(bubble.hasChats, isFalse);
      expect(removed.stored, isNull);
      await settleLiveStreams(tester, settleAnimations: false);
      expect(platform.appOpenings, 1);
      expect(bubble.hasChats, isFalse);

      platform
        ..emit(const AssistantClosed())
        ..emit(const AssistantOpened(resume: false));
      expect(assistant.isOpen, isFalse);
      expect(platform.appOpenings, 2);
    });

    for (final (allowsInSettings, outcome) in const [
      (true, 'Paired with Hermes'),
      (false, 'Open settings'),
    ]) {
      testWidgets(
        'should lead to "$outcome" after a visit to the settings that '
        'allowed the local network: $allowsInSettings',
        (tester) async {
          final service = buildTestPairingService(
            localNetwork: FakeLocalNetwork(
              isAllowed: false,
              allowsInSettings: allowsInSettings,
            ),
          );
          final code = await buildValidPairingCodeUri();
          ValueChanged<String>? detect;
          await tester.pumpWidget(
            _buildApp(
              pairingController: PairingController(service: service),
              chatStack: chatStack,
              onScannerMount: (onDetect) {
                detect = onDetect;
                return null;
              },
            ),
          );
          await tester.tap(find.text('Pair with Hermes'));
          await tester.pumpAndSettle();
          detect!(code);
          await tester.pumpAndSettle();

          expect(find.textContaining('Allow “Nearby devices”'), findsOneWidget);
          await tester.ensureVisible(find.text('Open settings'));
          await tester.tap(find.text('Open settings'));
          await tester.pumpAndSettle();

          expect(find.text(outcome), findsOneWidget);
        },
      );
    }

    group('for a paired relay on the local network', () {
      Future<void> comeBack(WidgetTester tester) async {
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
      }

      Future<FakeLocalNetwork> open(
        WidgetTester tester, {
        required bool isAllowed,
      }) async {
        final localNetwork = FakeLocalNetwork(isAllowed: isAllowed);
        final gateway = buildTestPairedGateway(
          relayUri: Uri.parse('ws://192.168.1.9:8080'),
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(
          _buildApp(
            pairingController: PairingController(
              initialState: PairingReady(gateway),
              service: buildTestPairingService(localNetwork: localNetwork),
            ),
            chatStack: chatStack,
          ),
        );
        await settleLiveStreams(tester, settleAnimations: false);
        return localNetwork;
      }

      testWidgets('should not ask again after a refusal', (tester) async {
        final localNetwork = await open(tester, isAllowed: false);
        await comeBack(tester);

        expect(localNetwork.requestedHosts, ['192.168.1.9']);
      });

      testWidgets('should check again whenever Apollo comes back', (
        tester,
      ) async {
        final localNetwork = await open(tester, isAllowed: true);
        await comeBack(tester);

        expect(localNetwork.requestedHosts, ['192.168.1.9', '192.168.1.9']);
      });
    });

    test('should ignore a refusal meant for an earlier pairing', () {
      final controller = PairingController(
        initialState: PairingReady(buildTestPairedGateway(deviceId: 'new')),
        service: buildTestPairingService(),
      )..markRevoked(deviceId: 'old');
      addTearDown(controller.dispose);

      expect(controller.state, isA<PairingReady>());
    });

    group('Desktop pairing', () {
      testWidgets(
        'should keep one masked code focused across the split and pair '
        'on Enter without opening the camera',
        (tester) async {
          useWindowSize(const Size(1240, 790));
          final repo = MemoryGatewayCredentialRepository();
          final controller = PairingController(
            service: buildTestPairingService(repository: repo),
          );
          final code = await buildValidPairingCodeUri();
          await tester.pumpWidget(
            _buildApp(
              pairingController: controller,
              chatStack: chatStack,
              onScannerMount: (_) => fail('Desktop must never open a camera'),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Pair with Hermes'), findsOneWidget);
          expect(find.text('hermes apollo pair'), findsOneWidget);
          expect(find.text('A direct line to your Hermes.'), findsOneWidget);
          final field = find.byType(EditableText);
          final editor = tester.widget<EditableText>(field);
          expect(editor.focusNode.hasFocus, isTrue);
          expect(editor.obscureText, isTrue);
          tester.testTextInput.enterText('  $code  ');
          await tester.pump();
          tester.view.physicalSize = const Size(599, 440);
          await tester.pumpAndSettle();
          expect(find.text('A direct line to your Hermes.'), findsNothing);
          expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();

          expect(find.text('Paired with Hermes'), findsOneWidget);
          expect(
            find.textContaining(RegExp('this device', caseSensitive: false)),
            findsNothing,
          );
          expect(repo.stored?.relayHostLabel, 'relay.example.com');
          expect(editor.controller.text, isEmpty);
        },
        variant: const TargetPlatformVariant({
          TargetPlatform.macOS,
          TargetPlatform.windows,
        }),
      );

      testWidgets(
        'should replace an invalid code inline in a short window at 2× scale',
        (tester) async {
          useWindowSize(const Size(480, 360));
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final controller = PairingController(
            service: buildTestPairingService(),
          );
          await tester.pumpWidget(
            _buildApp(pairingController: controller, chatStack: chatStack),
          );
          final field = find.byType(TextField);
          await tester.enterText(field, 'bad code');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();

          final error = find.text(
            'That does not look like an Apollo pairing code.',
          );
          expect(error, findsOneWidget);
          expect(find.textContaining('scan'), findsNothing);
          await tester.enterText(field, await buildValidPairingCodeUri());
          await tester.pumpAndSettle();
          expect(error, findsNothing);
          final submit = find.text('Pair this computer');
          await tester.ensureVisible(submit);
          await tester.tap(submit);
          await tester.pumpAndSettle();

          expect(find.text('Paired with Hermes'), findsOneWidget);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );

      testWidgets(
        'should prevent duplicate handshakes and retry a connection failure '
        'without showing transport details',
        (tester) async {
          final pending = Completer<PairCredentials>();
          final connector = StubPairingGatewayConnector();
          var attempts = 0;
          final service = buildTestPairingService(
            connector: StubPairingGatewayConnector(
              onPair: (code, device) {
                attempts++;
                if (attempts == 1) return pending.future;
                return connector.pair(code: code, deviceName: device);
              },
            ),
          );
          await tester.pumpWidget(
            _buildApp(
              pairingController: PairingController(service: service),
              chatStack: chatStack,
            ),
          );
          await tester.enterText(
            find.byType(TextField),
            await buildValidPairingCodeUri(),
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          pending.completeError(
            const RpcTransportException('private endpoint'),
          );
          await tester.pumpAndSettle();

          expect(attempts, 1);
          expect(find.textContaining('private endpoint'), findsNothing);
          expect(find.textContaining('try again'), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('Paired with Hermes'), findsOneWidget);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.macOS),
      );

      testWidgets(
        'should discard spent codes and accept a new one in the same field',
        (tester) async {
          final connector = StubPairingGatewayConnector();
          final service = buildTestPairingService(
            connector: StubPairingGatewayConnector(
              onPair: (code, device) {
                if (code.relayUri.host == 'expired.example.com') {
                  throw const PairingUnavailableException('spent');
                }
                return connector.pair(code: code, deviceName: device);
              },
            ),
          );
          await tester.pumpWidget(
            _buildApp(
              pairingController: PairingController(service: service),
              chatStack: chatStack,
            ),
          );
          final spent = await buildValidPairingCodeUri(
            relayUrl: 'wss://expired.example.com',
          );
          await tester.enterText(find.byType(TextField), spent);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(
            find.textContaining('Run hermes apollo pair again'),
            findsOneWidget,
          );
          final field = tester.widget<EditableText>(find.byType(EditableText));
          expect(field.controller.text, isEmpty);
          expect(field.focusNode.hasFocus, isTrue);

          tester.testTextInput.enterText(await buildValidPairingCodeUri());
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('Paired with Hermes'), findsOneWidget);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );

      testWidgets(
        'should return to code entry when Hermes refuses this computer, even '
        'if it was offline before',
        (tester) async {
          chatStack.gatewayClient.connectError =
              const ChatGatewayUnavailableException('offline');
          final controller = PairingController(
            initialState: PairingReady(buildTestPairedGateway()),
            service: buildTestPairingService(),
          );
          await tester.pumpWidget(
            _buildApp(pairingController: controller, chatStack: chatStack),
          );
          await settleLiveStreams(tester);
          expect(find.textContaining('no longer paired'), findsNothing);

          chatStack.gatewayClient.connectError =
              const ChatUnauthorizedException('revoked');
          chatStack.delayScheduler.fireNext();
          await settleLiveStreams(tester);

          expect(find.textContaining('no longer paired'), findsOneWidget);
          expect(find.text('Pair this computer'), findsOneWidget);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );

      testWidgets(
        'should offer code entry after revocation and clear it when erasing',
        (tester) async {
          final repo = MemoryGatewayCredentialRepository(
            buildTestPairedGateway(),
          );
          chatStack.gatewayClient.connectError =
              const ChatUnauthorizedException('revoked');
          final controller = PairingController(
            service: buildTestPairingService(repository: repo),
          );
          await controller.load();
          await tester.pumpWidget(
            _buildApp(pairingController: controller, chatStack: chatStack),
          );
          await settleLiveStreams(tester);
          expect(find.textContaining('no longer paired'), findsOneWidget);
          expect(
            find.textContaining(RegExp('this device', caseSensitive: false)),
            findsNothing,
          );
          await tester.enterText(find.byType(TextField), 'private');
          final erase = find.text('Erase conversations on this computer');
          await tester.ensureVisible(erase);
          await tester.tap(erase);
          await tester.pumpAndSettle();
          expect(repo.stored, isNotNull);
          await tester.tap(find.text('Unpair'));
          await settleLiveStreams(tester);

          expect(repo.stored, isNull);
          expect(erase, findsNothing);
          expect(find.text('Pair this computer'), findsOneWidget);
          final field = tester.widget<EditableText>(find.byType(EditableText));
          expect(field.controller.text, isEmpty);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.macOS),
      );
    });

    testWidgets(
      'should pair from Welcome through Paste sheet to Paired and New '
      'Conversation',
      (tester) async {
        final repo = MemoryGatewayCredentialRepository();
        final service = buildTestPairingService(repository: repo);
        final controller = PairingController(service: service);
        final validCode = await buildValidPairingCodeUri();

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );

        expect(find.text('Apollo'), findsOneWidget);
        expect(find.text('A direct line to your Hermes.'), findsOneWidget);
        expect(find.text('Pair with Hermes'), findsOneWidget);

        await tester.tap(find.text('Pair with Hermes'));
        await tester.pumpAndSettle();

        expect(
          find.text('Point at the code Hermes is showing'),
          findsOneWidget,
        );
        expect(find.text('Paste pairing code'), findsOneWidget);

        await tester.tap(find.text('Paste pairing code'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), validCode);
        await tester.pump();
        await tester.tap(find.text('Pair with Hermes').last);
        await tester.pumpAndSettle();

        expect(find.text('Paired with Hermes'), findsOneWidget);
        expect(find.text('relay.example.com'), findsOneWidget);
        expect(repo.stored, isNotNull);

        await tester.ensureVisible(find.text('Continue'));
        await tester.tap(find.text('Continue'));
        await settleLiveStreams(tester);

        expect(find.text('Ask anything'), findsOneWidget);
      },
    );

    testWidgets('should trigger pairing when QR scanner detects a valid code', (
      tester,
    ) async {
      final service = buildTestPairingService();
      final controller = PairingController(service: service);
      final validCode = await buildValidPairingCodeUri();
      ValueChanged<String>? triggerDetect;

      await tester.pumpWidget(
        _buildApp(
          pairingController: controller,
          chatStack: chatStack,
          onScannerMount: (onDetect) {
            triggerDetect = onDetect;
            return null;
          },
        ),
      );

      await tester.tap(find.text('Pair with Hermes'));
      await tester.pumpAndSettle();

      triggerDetect!(validCode);
      await tester.pumpAndSettle();

      expect(find.text('Paired with Hermes'), findsOneWidget);
    });

    testWidgets(
      'should show inline error on scan screen when pasted code is malformed',
      (tester) async {
        final controller = PairingController(
          service: buildTestPairingService(),
        );

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        await tester.tap(find.text('Pair with Hermes'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Paste pairing code'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'not-a-pairing-code');
        await tester.pump();
        await tester.tap(find.text('Pair with Hermes').last);
        await tester.pumpAndSettle();

        expect(
          find.text('That does not look like an Apollo pairing code.'),
          findsOneWidget,
        );
        expect(
          find.text('Point at the code Hermes is showing'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'should show expired screen when pairing code is spent or expired',
      (tester) async {
        final service = buildTestPairingService(
          connector: StubPairingGatewayConnector(
            onPair: (_, _) =>
                Future.error(const UnauthorizedRpcException('refused')),
          ),
        );
        final controller = PairingController(service: service);
        final validCode = await buildValidPairingCodeUri();

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        controller.startPairing();
        await tester.pumpAndSettle();

        await controller.submitPairingCode(validCode);
        await tester.pumpAndSettle();

        expect(find.text('This code has expired'), findsOneWidget);
        expect(find.text('Scan a new code'), findsOneWidget);

        await tester.tap(find.text('Scan a new code'));
        await tester.pumpAndSettle();
        expect(
          find.text('Point at the code Hermes is showing'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'should show revoked screen when stored credentials are rejected and '
      'reset on erase',
      (tester) async {
        final repo = MemoryGatewayCredentialRepository(
          buildTestPairedGateway(),
        );
        chatStack.gatewayClient.connectError = const ChatUnauthorizedException(
          'revoked',
        );
        final connector = StubPairingGatewayConnector();
        final controller = PairingController(
          service: buildTestPairingService(
            repository: repo,
            connector: connector,
          ),
        );

        await controller.load();
        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        await settleLiveStreams(tester);

        expect(chatStack.gatewayClient.connectedTargets, hasLength(1));
        expect(connector.verifications, 0);
        expect(find.text('This device is no longer paired'), findsOneWidget);
        expect(find.text('Pair again'), findsOneWidget);
        expect(find.text('Erase conversations on this device'), findsOneWidget);

        await tester.tap(find.text('Erase conversations on this device'));
        await settleLiveStreams(tester);

        expect(repo.stored, isNull);
        expect(find.text('A direct line to your Hermes.'), findsOneWidget);
      },
    );

    testWidgets(
      'should stay paired in chat shell and report Out of reach in settings '
      'when relay is unreachable',
      (tester) async {
        chatStack.gatewayClient.connectError =
            const ChatGatewayUnavailableException('Hermes gateway is offline');
        final repo = MemoryGatewayCredentialRepository(
          buildTestPairedGateway(),
        );
        final connector = StubPairingGatewayConnector();
        final controller = PairingController(
          service: buildTestPairingService(
            repository: repo,
            connector: connector,
          ),
        );

        await controller.load();
        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        expect(find.text('Ask anything'), findsOneWidget);
        await settleLiveStreams(tester);
        expect(chatStack.gatewayClient.connectedTargets, hasLength(1));
        expect(connector.verifications, 0);
        expect(find.text('This device is no longer paired'), findsNothing);

        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Out of reach'), findsOneWidget);
      },
    );

    testWidgets('should check the pairing on request while connected', (
      tester,
    ) async {
      final connector = StubPairingGatewayConnector(
        onVerify: (_) async => const GatewayRevoked(),
      );
      await tester.pumpWidget(
        _buildApp(
          pairingController: PairingController(
            initialState: PairingReady(buildTestPairedGateway()),
            service: buildTestPairingService(connector: connector),
          ),
          chatStack: chatStack,
        ),
      );
      await settleLiveStreams(tester);
      expect(connector.verifications, 0);

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Online'));
      await tester.pumpAndSettle();

      expect(connector.verifications, 1);
      expect(find.text('This device is no longer paired'), findsOneWidget);
    });

    testWidgets('should find out while connecting that Hermes is too new and '
        'return to the chat once a retry succeeds', (tester) async {
      chatStack.gatewayClient.connectError = const ChatVersionMismatchException(
        'upgrade required',
        mismatch: ProtocolMismatch(
          pluginProtocolVersion: apolloProtocolVersion + 1,
        ),
      );
      final connector = StubPairingGatewayConnector();
      final controller = PairingController(
        service: buildTestPairingService(
          repository: MemoryGatewayCredentialRepository(
            buildTestPairedGateway(),
          ),
          connector: connector,
        ),
      );
      final attempts = chatStack.gatewayClient.connectedTargets;
      final mismatch = find.text('Update Apollo to keep talking');
      final retry = find.text('Check again');

      await controller.load();
      await tester.pumpWidget(
        _buildApp(pairingController: controller, chatStack: chatStack),
      );
      await settleLiveStreams(tester);
      expect(mismatch, findsOneWidget);
      expect(
        find.text('protocol ${apolloProtocolVersion + 1}'),
        findsOneWidget,
      );
      expect(attempts, hasLength(1));

      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await settleLiveStreams(tester);
      expect(mismatch, findsOneWidget);
      expect(attempts, hasLength(2));

      chatStack.gatewayClient.connectError = null;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await settleLiveStreams(tester);
      expect(mismatch, findsNothing);
      expect(find.text('Ask anything'), findsOneWidget);
      expect(attempts, hasLength(3));
      expect(connector.verifications, 0);
    });

    testWidgets('should ask before going back from a version mismatch erases '
        'the pairing', (tester) async {
      final repo = MemoryGatewayCredentialRepository(buildTestPairedGateway());
      chatStack.gatewayClient.connectError = const ChatVersionMismatchException(
        'upgrade required',
        mismatch: ProtocolMismatch(
          pluginProtocolVersion: apolloProtocolVersion + 1,
        ),
      );
      final controller = PairingController(
        service: buildTestPairingService(repository: repo),
      );
      await controller.load();
      await tester.pumpWidget(
        _buildApp(pairingController: controller, chatStack: chatStack),
      );
      await settleLiveStreams(tester);
      final back = find.text('Back');

      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('Unpair this device?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settleLiveStreams(tester);
      expect(repo.stored, isNotNull);
      expect(find.text('Update Apollo to keep talking'), findsOneWidget);

      await tester.tap(back);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpair'));
      await settleLiveStreams(tester);
      expect(repo.stored, isNull);
      expect(find.text('A direct line to your Hermes.'), findsOneWidget);
    });

    group('with app updates', () {
      const channel = MethodChannel('apollo/updates');
      late Map<String, Object?> status;
      late List<String> actions;

      setUp(() {
        final binding = TestWidgetsFlutterBinding.ensureInitialized()
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        actions = [];
        status = {
          'installed': '1.0.0',
          'checks': true,
          'downloads': false,
          'allowed': false,
          'checking': false,
          'phase': 'idle',
          'checked': 1797105600000,
        };
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          if (call.method == 'status') return {...status};
          actions.add(call.method);
          if (call.method == 'check') status['version'] = '2.0.0';
          return null;
        });
        addTearDown(
          () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          ),
        );
      });

      void refuseVersion(int pluginVersion) =>
          chatStack.gatewayClient.connectError = ChatVersionMismatchException(
            'unsupported',
            mismatch: ProtocolMismatch(pluginProtocolVersion: pluginVersion),
          );

      Future<PairingController> openApp(WidgetTester tester) async {
        final controller = PairingController(
          service: buildTestPairingService(),
          initialState: PairingReady(buildTestPairedGateway()),
        );
        await tester.pumpWidget(
          _buildApp(
            pairingController: controller,
            chatStack: chatStack,
            updates: const NativeUpdates(channel),
          ),
        );
        await settleLiveStreams(tester);
        return controller;
      }

      testWidgets('should also look for a new Apollo when checking again '
          'while Hermes is too new', (tester) async {
        refuseVersion(apolloProtocolVersion + 1);
        await openApp(tester);
        expect(find.text('Up to date'), findsOneWidget);

        final retry = find.text('Check again');
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await settleLiveStreams(tester);

        expect(find.text('Update Apollo to keep talking'), findsOneWidget);
        expect(find.text('Update available'), findsOneWidget);
        expect(chatStack.gatewayClient.connectedTargets, hasLength(2));
      });

      testWidgets('should only try Hermes when checking again while Hermes '
          'is too old', (tester) async {
        refuseVersion(apolloProtocolVersion - 1);
        await openApp(tester);
        expect(find.text('Update your Hermes plugin'), findsOneWidget);

        final retry = find.text('Check again');
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await settleLiveStreams(tester);

        expect(actions, isEmpty);
        expect(chatStack.gatewayClient.connectedTargets, hasLength(2));
      });

      testWidgets('should keep Updates open when Hermes turns out to be too '
          'new and leave the old settings behind', (tester) async {
        final controller = await openApp(tester);
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Updates'), 200);
        await tester.tap(find.text('Updates'));
        await tester.pumpAndSettle();

        controller.markVersionMismatch(
          deviceId: buildTestPairedGateway().deviceId,
          mismatch: const ProtocolMismatch(
            pluginProtocolVersion: apolloProtocolVersion + 1,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Check now'));
        await tester.pumpAndSettle();
        expect(find.text('Apollo 2.0.0'), findsOneWidget);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Update Apollo to keep talking'), findsOneWidget);
        expect(find.byTooltip('Back'), findsNothing);
      });
    });

    test('should ignore a version mismatch from an earlier pairing', () {
      final controller =
          PairingController(
            initialState: PairingReady(buildTestPairedGateway(deviceId: 'new')),
            service: buildTestPairingService(),
          )..markVersionMismatch(
            deviceId: 'old',
            mismatch: const ProtocolMismatch(pluginProtocolVersion: 7),
          );
      addTearDown(controller.dispose);

      expect(controller.state, isA<PairingReady>());
    });

    testWidgets(
      'should show protocol version mismatch screen when plugin requires '
      'newer protocol',
      (tester) async {
        final service = buildTestPairingService(
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => Future.error(
              const UnsupportedProtocolVersionException(
                'upgrade required',
                protocolVersion: apolloProtocolVersion + 1,
              ),
            ),
          ),
        );
        final controller = PairingController(service: service);
        final validCode = await buildValidPairingCodeUri();

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        controller.startPairing();
        await controller.submitPairingCode(validCode);
        await tester.pumpAndSettle();

        expect(find.text('Update Apollo to keep talking'), findsOneWidget);
        expect(find.text('protocol $apolloProtocolVersion'), findsOneWidget);
        expect(
          find.text('protocol ${apolloProtocolVersion + 1}'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'should render Welcome, Paired, and error screens without overflow '
      'at 2x text scale',
      (tester) async {
        final gateway = buildTestPairedGateway();
        final states = <PairingFlowState>[
          const PairingWelcome(),
          const PairingExpired(),
          PairingSuccess(gateway),
          PairingRevoked(gateway),
          const PairingVersionMismatchState(
            mismatch: ProtocolMismatch(
              pluginProtocolVersion: apolloProtocolVersion + 1,
            ),
          ),
        ];

        for (final state in states) {
          final controller = PairingController(
            service: buildTestPairingService(),
            initialState: state,
          );
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: _buildApp(
                pairingController: controller,
                chatStack: chatStack,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
