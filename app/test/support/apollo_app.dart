import 'package:apollo/app.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance_fakes.dart';
import 'chat_fakes.dart';
import 'chat_widget_helpers.dart';
import 'pairing_fakes.dart';

/// Shows the whole app in a computer's window, unpaired without a [gateway].
Future<void> pumpApollo(WidgetTester tester, {PairedGateway? gateway}) async {
  useWindowSize(const Size(1000, 700));
  final stack = await TestChatStack.open();
  await tester.pumpWidget(
    ApolloApp(
      config: AppConfig.forEnvironment(AppEnvironment.dev, isReleaseMode: true),
      appearanceController: AppearanceController(
        repository: MemoryAppearanceRepository(),
      ),
      pairingController: PairingController(
        service: buildTestPairingService(
          repository: MemoryGatewayCredentialRepository(gateway),
        ),
        initialState: gateway == null
            ? const PairingWelcome()
            : PairingReady(gateway),
      ),
      chatController: stack.controller,
    ),
  );
  await tester.pumpAndSettle();
}
