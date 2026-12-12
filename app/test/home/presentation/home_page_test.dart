import 'package:apollo/app.dart';
import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/pairing_fakes.dart';

PairingController _readyPairingController() {
  return PairingController(
    service: buildTestPairingService(),
    initialState: PairingReady(
      gateway: buildTestPairedGateway(),
      connectionStatus: GatewayConnectionStatus.connected,
    ),
  );
}

void main() {
  group('ApolloApp', () {
    late TestChatStack chatStack;

    setUp(() async {
      chatStack = await TestChatStack.open();
    });

    tearDown(() async {
      await chatStack.dispose();
    });

    testWidgets(
      'should open New Conversation when paired and show debug banner in dev',
      (tester) async {
        final config = AppConfig.forEnvironment(
          AppEnvironment.dev,
          isReleaseMode: false,
        );
        const repository = FakeAppInfoRepository(
          AppInfo(title: 'Apollo Dev', message: 'Ready'),
        );
        final appearanceController = AppearanceController(
          repository: MemoryAppearanceRepository(),
        );

        await tester.pumpWidget(
          ApolloApp(
            config: config,
            appInfoRepository: repository,
            appearanceController: appearanceController,
            pairingController: _readyPairingController(),
            chatController: chatStack.controller,
          ),
        );

        expect(find.text('Ask Hermes anything'), findsOneWidget);
        expect(find.byType(CheckedModeBanner), findsOneWidget);

        await tester.tap(find.byTooltip('Menu and settings'));
        await tester.pumpAndSettle();

        expect(find.text('Apollo Dev'), findsOneWidget);
        expect(find.text('Ready'), findsOneWidget);
      },
    );

    testWidgets('should hide debug banner in prod configuration', (
      tester,
    ) async {
      final config = AppConfig.forEnvironment(
        AppEnvironment.prod,
        isReleaseMode: true,
      );
      const repository = FakeAppInfoRepository(
        AppInfo(title: 'Apollo', message: 'Ready'),
      );
      final appearanceController = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );

      await tester.pumpWidget(
        ApolloApp(
          config: config,
          appInfoRepository: repository,
          appearanceController: appearanceController,
          pairingController: _readyPairingController(),
          chatController: chatStack.controller,
        ),
      );

      expect(find.text('Ask Hermes anything'), findsOneWidget);
      expect(find.byType(CheckedModeBanner), findsNothing);
    });

    testWidgets(
      'should switch live theme to Catppuccin Mocha when Dark tapped in '
      'settings',
      (tester) async {
        final repo = MemoryAppearanceRepository();
        final controller = AppearanceController(repository: repo);
        final config = AppConfig.forEnvironment(
          AppEnvironment.dev,
          isReleaseMode: false,
        );
        const appInfoRepo = FakeAppInfoRepository(
          AppInfo(title: 'Apollo Dev', message: 'Hello, Apollo!'),
        );

        await tester.pumpWidget(
          ApolloApp(
            config: config,
            appInfoRepository: appInfoRepo,
            appearanceController: controller,
            pairingController: _readyPairingController(),
            chatController: chatStack.controller,
          ),
        );

        await tester.tap(find.byTooltip('Menu and settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();

        expect(find.text('Catppuccin Mocha'), findsOneWidget);
        expect(repo.savedModes, equals([AppearanceMode.dark]));
      },
    );

    testWidgets(
      'should switch live theme to Catppuccin Latte when Light tapped in '
      'settings',
      (tester) async {
        final repo = MemoryAppearanceRepository(AppearanceMode.dark);
        final controller = AppearanceController(
          repository: repo,
          initialMode: AppearanceMode.dark,
        );
        final config = AppConfig.forEnvironment(
          AppEnvironment.dev,
          isReleaseMode: false,
        );
        const appInfoRepo = FakeAppInfoRepository(
          AppInfo(title: 'Apollo Dev', message: 'Hello, Apollo!'),
        );

        await tester.pumpWidget(
          ApolloApp(
            config: config,
            appInfoRepository: appInfoRepo,
            appearanceController: controller,
            pairingController: _readyPairingController(),
            chatController: chatStack.controller,
          ),
        );

        await tester.tap(find.byTooltip('Menu and settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();

        expect(find.text('Catppuccin Latte'), findsOneWidget);
        expect(repo.savedModes, equals([AppearanceMode.light]));
      },
    );
  });
}
