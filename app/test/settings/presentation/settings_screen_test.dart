import 'package:apollo/app.dart';
import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/pairing/presentation/pairing_scan_screen.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

PairingController _readyPairingController({
  MemoryGatewayCredentialRepository? credentials,
  PairingGatewayConnector? connector,
}) {
  final gateway = buildTestPairedGateway();
  return PairingController(
    service: buildTestPairingService(
      repository: credentials ?? MemoryGatewayCredentialRepository(gateway),
      connector: connector,
    ),
    initialState: PairingReady(gateway),
  );
}

Future<void> _openSettingsFromNewConversation(WidgetTester tester) async {
  await settleLiveStreams(tester);
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
}

void main() {
  group('ApolloApp and SettingsScreen', () {
    late TestChatStack chatStack;

    setUp(() async {
      chatStack = await TestChatStack.open();
    });

    ApolloApp app(
      AppEnvironment environment,
      PairingController pairing, {
      AppearanceController? appearance,
      TransitionBuilder? windowBuilder,
      PairingScannerViewBuilder? scannerViewBuilder,
    }) => ApolloApp(
      config: AppConfig.forEnvironment(
        environment,
        isReleaseMode: environment == AppEnvironment.prod,
      ),
      appearanceController:
          appearance ??
          AppearanceController(repository: MemoryAppearanceRepository()),
      pairingController: pairing,
      chatController: chatStack.controller,
      windowBuilder: windowBuilder,
      scannerViewBuilder: scannerViewBuilder,
    );

    Future<void> openDesktopSettings(
      WidgetTester tester,
      PairingController controller, {
      TransitionBuilder? windowBuilder,
    }) async {
      useWindowSize(const Size(1200, 780));
      await tester.pumpWidget(
        app(
          AppEnvironment.prod,
          controller,
          windowBuilder: windowBuilder,
          scannerViewBuilder: (_, _) =>
              fail('Desktop must never open a camera'),
        ),
      );
      await _openSettingsFromNewConversation(tester);
    }

    testWidgets(
      'should keep the desktop title bar in sync when switching between '
      'system and explicit appearance',
      (tester) async {
        const channel = MethodChannel('apollo/window');
        final messenger = tester.binding.defaultBinaryMessenger;
        Object? titleBar;
        messenger.setMockMethodCallHandler(channel, (call) async {
          titleBar = call.arguments;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final light = {
          'background': ApolloColors.latte.bg.toARGB32(),
          'foreground': ApolloColors.latte.ink.toARGB32(),
          'dark': false,
        };
        final dark = {
          'background': ApolloColors.mocha.bg.toARGB32(),
          'foreground': ApolloColors.mocha.ink.toARGB32(),
          'dark': true,
        };

        await openDesktopSettings(
          tester,
          _readyPairingController(),
          windowBuilder: desktopTitleBar(channel),
        );
        expect(titleBar, light);

        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await tester.pumpAndSettle();
        expect(titleBar, dark);

        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        expect(titleBar, light);

        await tester.tap(find.text('Auto'));
        await tester.pumpAndSettle();
        expect(titleBar, dark);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }),
    );

    testWidgets(
      'should preserve the previous desktop pairing and conversations when '
      'a different Hermes is incompatible',
      (tester) async {
        final gateway = buildTestPairedGateway();
        final credentials = MemoryGatewayCredentialRepository(gateway);
        final pairing = _readyPairingController(
          credentials: credentials,
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => throw const UnsupportedProtocolVersionException(
              'upgrade required',
              protocolVersion: apolloProtocolVersion + 1,
            ),
          ),
        );
        await pairing.load();
        chatStack.gatewayClient.syncedConversations = [
          Conversation(
            id: 'old',
            title: 'Original gateway',
            latestMessageId: 1,
            updatedAt: DateTime.utc(2026, 12, 10, 12),
          ),
        ];
        await openDesktopSettings(tester, pairing);
        await tester.tap(find.text('Pair a different Hermes'));
        await tester.pumpAndSettle();
        final code = await buildValidPairingCodeUri(
          relayUrl: 'wss://other.example.com',
        );
        await tester.enterText(find.byType(EditableText), code);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.textContaining('Update Apollo'), findsOneWidget);
        expect(find.text('Pair this computer'), findsOneWidget);
        expect(credentials.stored, same(gateway));
        final conversations = await tester.runAsync(
          () => chatStack.conversations.watchAll().first,
        );
        expect(conversations?.single.id, 'old');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settleLiveStreams(tester);
        expect(find.text('Pair this computer'), findsNothing);
        expect(pairing.currentGateway, same(gateway));
        expect(find.text('Original gateway'), findsWidgets);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'should confirm unpairing the computer and reopen code entry after '
      'a desktop resize',
      (tester) async {
        final credentials = MemoryGatewayCredentialRepository(
          buildTestPairedGateway(),
        );
        final pairing = _readyPairingController(credentials: credentials);
        await openDesktopSettings(tester, pairing);
        expect(find.text('This computer'), findsOneWidget);
        expect(
          find.textContaining(RegExp('this device', caseSensitive: false)),
          findsNothing,
        );
        tester.view.physicalSize = const Size(560, 480);
        await tester.pumpAndSettle();
        final unpair = find.text('Unpair this computer');
        await tester.ensureVisible(unpair);
        await tester.tap(unpair);
        await tester.pumpAndSettle();
        expect(find.text('Unpair this computer?'), findsOneWidget);
        expect(
          find.textContaining(RegExp('this device', caseSensitive: false)),
          findsNothing,
        );
        expect(credentials.stored, isNotNull);
        await tester.tap(find.text('Unpair'));
        await settleLiveStreams(tester);

        expect(credentials.stored, isNull);
        expect(find.text('Pair this computer'), findsOneWidget);
        expect(find.text('Pair a different Hermes'), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets('should save appearance before pairing on a small screen', (
      tester,
    ) async {
      useWindowSize(const Size(320, 480));
      final repository = MemoryAppearanceRepository();
      final controller = AppearanceController(repository: repository);
      final pairing = PairingController(service: buildTestPairingService());
      await tester.pumpWidget(
        app(AppEnvironment.prod, pairing, appearance: controller),
      );

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Hermes'), findsNothing);
      expect(find.text('Chat bubbles'), findsNothing);
      expect(find.text('Pair a different Hermes'), findsNothing);
      expect(find.text('Unpair this device'), findsNothing);

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(
        tester.element(find.text('Appearance')).apolloColors.bg,
        ApolloColors.mocha.bg,
      );
      await tester.tap(find.text('Auto'));
      await tester.pumpAndSettle();
      expect(
        tester.element(find.text('Appearance')).apolloColors.bg,
        ApolloColors.latte.bg,
      );
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(repository.savedModes, [
        AppearanceMode.dark,
        AppearanceMode.auto,
        AppearanceMode.light,
      ]);

      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pair with Hermes'));
      await tester.tap(find.text('Pair with Hermes'));
      await tester.pumpAndSettle();
      expect(find.text('Paste pairing code'), findsOneWidget);
    });

    testWidgets(
      'should open New Conversation when paired, show debug banner in dev, '
      'and display Hermes gateway info in Settings',
      (tester) async {
        final pairingController = _readyPairingController();

        await tester.pumpWidget(app(AppEnvironment.dev, pairingController));

        expect(find.text('Ask anything'), findsOneWidget);
        expect(find.byType(CheckedModeBanner), findsOneWidget);

        await _openSettingsFromNewConversation(tester);

        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Hermes'), findsOneWidget);
        expect(find.text('Online'), findsOneWidget);
        expect(
          find.text(buildTestPairedGateway().formattedFingerprint),
          findsOneWidget,
        );
        expect(find.text('relay.example.com'), findsOneWidget);
        expect(find.text('End to end · Noise'), findsOneWidget);
        expect(find.text('Appearance'), findsOneWidget);
        expect(find.text('Pair a different Hermes'), findsOneWidget);
        expect(find.text('Unpair this device'), findsOneWidget);
      },
    );

    testWidgets('should hide debug banner in prod configuration', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(AppEnvironment.prod, _readyPairingController()),
      );

      expect(find.text('Ask anything'), findsOneWidget);
      await settleLiveStreams(tester);
      expect(find.byType(CheckedModeBanner), findsNothing);
    });

    testWidgets(
      'should clear a 4404 in open desktop Settings when chat reconnects '
      'even if the pairing check failed',
      (tester) async {
        const offline =
            'Hermes gateway is currently unavailable (close code 4404)';
        final pairing = _readyPairingController(
          connector: StubPairingGatewayConnector(
            onVerify: (_) async => const GatewayUnreachable(),
          ),
        );
        await openDesktopSettings(tester, pairing);
        final online = find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.text('Online'),
        );
        expect(online, findsOneWidget);

        chatStack.gatewayClient
          ..connectError = const ChatGatewayUnavailableException(offline)
          ..emitConnectionState(ChatGatewayConnectionState.disconnected);
        await settleLiveStreams(tester);
        expect(chatStack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);
        expect(online, findsNothing);
        expect(find.text('Out of reach'), findsOneWidget);
        expect(find.text(offline), findsOneWidget);

        chatStack.gatewayClient.connectError = null;
        expect(chatStack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester);
        expect(online, findsOneWidget);
        expect(find.text(offline), findsNothing);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }),
    );

    testWidgets(
      'should update Settings status live when rechecking connection',
      (tester) async {
        chatStack.gatewayClient.connectError =
            const ChatGatewayUnavailableException('Hermes gateway is offline');
        final pairingController = _readyPairingController();

        await tester.pumpWidget(app(AppEnvironment.dev, pairingController));

        await _openSettingsFromNewConversation(tester);
        expect(find.text('Out of reach'), findsOneWidget);
        expect(find.text('Hermes gateway is offline'), findsOneWidget);

        chatStack.gatewayClient.connectError = null;
        await tester.tap(find.text('Out of reach'));
        await settleLiveStreams(tester);

        expect(find.text('Online'), findsOneWidget);
        expect(find.text('Hermes gateway is offline'), findsNothing);
      },
    );

    testWidgets(
      'should open scanner for Pair a different Hermes, return safely on '
      'cancel, and clear old local conversations when pairing a new gateway',
      (tester) async {
        chatStack.gatewayClient.syncedConversations = [
          Conversation(
            id: 'conv-old',
            title: 'Old Hermes chat',
            latestMessageId: 1,
            updatedAt: DateTime.utc(2026, 12, 10, 12),
          ),
        ];
        final pairingController = _readyPairingController();

        await tester.pumpWidget(
          app(
            AppEnvironment.dev,
            pairingController,
            scannerViewBuilder: (_, _) => const SizedBox.shrink(),
          ),
        );
        await settleLiveStreams(tester);
        expect(
          await tester.runAsync(() => chatStack.conversations.watchAll().first),
          hasLength(1),
        );

        await _openSettingsFromNewConversation(tester);
        await tester.tap(find.text('Pair a different Hermes'));
        await tester.pumpAndSettle();

        expect(
          find.text('Point at the code Hermes is showing'),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close'));
        await settleLiveStreams(tester);

        expect(find.text('Ask anything'), findsOneWidget);
        expect(
          await tester.runAsync(() => chatStack.conversations.watchAll().first),
          hasLength(1),
        );

        await _openSettingsFromNewConversation(tester);
        await tester.tap(find.text('Pair a different Hermes'));
        await tester.pumpAndSettle();

        final newGatewayCode = await tester.runAsync(
          () => buildValidPairingCodeUri(
            publicKey: Uint8List.fromList(List<int>.filled(32, 0x99)),
            pairingSecret: Uint8List.fromList(List<int>.filled(32, 0x88)),
          ),
        );
        await tester.tap(find.text('Paste pairing code'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), newGatewayCode!);
        await tester.pump();
        await tester.tap(find.text('Pair with Hermes').last);
        await settleLiveStreams(tester);

        expect(find.text('Paired with Hermes'), findsOneWidget);
        expect(
          await tester.runAsync(() => chatStack.conversations.watchAll().first),
          isEmpty,
        );
      },
    );

    testWidgets(
      'should confirm before unpairing and clear local data and credentials',
      (tester) async {
        chatStack.gatewayClient.syncedConversations = [
          Conversation(
            id: 'conv-erase',
            title: 'Secret chat',
            latestMessageId: 1,
            updatedAt: DateTime.utc(2026, 12, 10, 12),
          ),
        ];
        final credentials = MemoryGatewayCredentialRepository(
          buildTestPairedGateway(),
        );
        final pairingController = _readyPairingController(
          credentials: credentials,
        );

        await tester.pumpWidget(app(AppEnvironment.dev, pairingController));
        await tester.pumpAndSettle();

        await _openSettingsFromNewConversation(tester);
        await tester.tap(find.text('Unpair this device'));
        await tester.pumpAndSettle();

        expect(find.text('Unpair this device?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(credentials.stored, isNotNull);

        await tester.tap(find.text('Unpair this device'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Unpair'));
        await settleLiveStreams(tester);

        expect(find.text('Pair with Hermes'), findsOneWidget);
        expect(credentials.stored, isNull);
        expect(
          await tester.runAsync(() => chatStack.conversations.watchAll().first),
          isEmpty,
        );
      },
    );
  });
}
