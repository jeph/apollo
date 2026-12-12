import 'package:apollo/app.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

Widget _buildApp({
  required PairingController pairingController,
  required TestChatStack chatStack,
  ValueChanged<String>? Function(ValueChanged<String> onDetect)? onScannerMount,
}) {
  final config = AppConfig.forEnvironment(
    AppEnvironment.dev,
    isReleaseMode: false,
  );
  const appInfoRepo = FakeAppInfoRepository(
    AppInfo(title: 'Apollo Dev', message: 'Hello, Apollo!'),
  );
  final appearanceController = AppearanceController(
    repository: MemoryAppearanceRepository(),
  );

  return ApolloApp(
    config: config,
    appInfoRepository: appInfoRepo,
    appearanceController: appearanceController,
    pairingController: pairingController,
    chatController: chatStack.controller,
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

    tearDown(() async {
      await chatStack.dispose();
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

        expect(find.text('Ask Hermes anything'), findsOneWidget);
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
            onPair: (_, _) => Future.error(
              const NoiseHandshakeFailedException('handshake refused'),
            ),
          ),
        );
        final controller = PairingController(service: service);
        final validCode = await buildValidPairingCodeUri();

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        controller.openScanner();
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
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onVerify: (_) async => const GatewayRevoked(),
          ),
        );
        final controller = PairingController(service: service);

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        await controller.load();
        await tester.pumpAndSettle();

        expect(find.text('This phone is no longer paired'), findsOneWidget);
        expect(find.text('Pair again'), findsOneWidget);
        expect(find.text('Erase conversations on this phone'), findsOneWidget);

        await tester.tap(find.text('Erase conversations on this phone'));
        await settleLiveStreams(tester);

        expect(repo.stored, isNull);
        expect(find.text('A direct line to your Hermes.'), findsOneWidget);
      },
    );

    testWidgets(
      'should stay paired in chat shell and report Out of reach in settings '
      'when relay is unreachable',
      (tester) async {
        final repo = MemoryGatewayCredentialRepository(
          buildTestPairedGateway(),
        );
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onVerify: (_) async =>
                const GatewayUnreachable('Hermes gateway is offline'),
          ),
        );
        final controller = PairingController(service: service);

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        await controller.load();
        await tester.pumpAndSettle();

        expect(find.text('Ask Hermes anything'), findsOneWidget);
        await settleLiveStreams(tester);
        expect(find.text('This phone is no longer paired'), findsNothing);

        await tester.tap(find.byTooltip('Conversations'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Out of reach'), findsOneWidget);
      },
    );

    testWidgets(
      'should show protocol version mismatch screen when plugin requires '
      'newer protocol',
      (tester) async {
        final service = buildTestPairingService(
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => Future.error(
              const UnsupportedProtocolVersionException(
                'upgrade required',
                minProtocolVersion: 4,
                maxProtocolVersion: 4,
              ),
            ),
          ),
        );
        final controller = PairingController(service: service);
        final validCode = await buildValidPairingCodeUri();

        await tester.pumpWidget(
          _buildApp(pairingController: controller, chatStack: chatStack),
        );
        controller.openScanner();
        await controller.submitPairingCode(validCode);
        await tester.pumpAndSettle();

        expect(find.text('Update Apollo to keep talking'), findsOneWidget);
        expect(find.text('protocol 1'), findsOneWidget);
        expect(find.text('protocol 4'), findsOneWidget);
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
              appProtocolVersion: 1,
              pluginMinProtocolVersion: 2,
              pluginMaxProtocolVersion: 2,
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
