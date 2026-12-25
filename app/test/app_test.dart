import 'package:apollo/app.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/appearance_fakes.dart';
import 'support/chat_fakes.dart';
import 'support/chat_widget_helpers.dart';
import 'support/pairing_fakes.dart';

void main() {
  group('ApolloApp', () {
    testWidgets('should show a working chat as moving', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1200, 800);
      addTearDown(tester.view.reset);
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        Conversation(
          id: 'trip',
          title: 'Trip',
          latestMessageId: 1,
          updatedAt: now,
        ),
      ];
      final gateway = buildTestPairedGateway();
      await tester.pumpWidget(
        ApolloApp(
          config: AppConfig.forEnvironment(
            AppEnvironment.prod,
            isReleaseMode: true,
          ),
          appearanceController: AppearanceController(
            repository: MemoryAppearanceRepository(),
          ),
          pairingController: PairingController(
            service: buildTestPairingService(
              repository: MemoryGatewayCredentialRepository(gateway),
            ),
            initialState: PairingReady(gateway),
          ),
          chatController: stack.controller,
        ),
      );
      await settleLiveStreams(tester);

      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: 'trip',
          status: ChatTurnStatus.started,
          timestamp: now,
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);

      expect(find.bySemanticsLabel(RegExp('Working')), findsOneWidget);
      expect(
        await countFrames(tester, const Duration(seconds: 1)),
        closeTo(12, 1),
      );
    });
  });
}
