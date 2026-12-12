import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/home/domain/app_info_repository.dart';
import 'package:apollo/pairing/presentation/paired_screen.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/pairing/presentation/pairing_error_screens.dart';
import 'package:apollo/pairing/presentation/pairing_scan_screen.dart';
import 'package:apollo/pairing/presentation/welcome_screen.dart';
import 'package:material_ui/material_ui.dart';

class ApolloApp extends StatelessWidget {
  const new({
    required this.config,
    required this.appInfoRepository,
    required this.appearanceController,
    required this.pairingController,
    required this.chatController,
    this.scannerViewBuilder,
    super.key,
  });

  final AppConfig config;
  final AppInfoRepository appInfoRepository;
  final AppearanceController appearanceController;
  final PairingController pairingController;
  final ChatController chatController;
  final PairingScannerViewBuilder? scannerViewBuilder;

  Future<void> _unpairAndErase() async {
    await chatController.clearLocalData();
    await pairingController.unpairAndReset();
  }

  @override
  Widget build(BuildContext context) {
    final appInfo = appInfoRepository.load();
    return ListenableBuilder(
      listenable: Listenable.merge([appearanceController, pairingController]),
      builder: (context, _) {
        return MaterialApp(
          title: appInfo.title,
          debugShowCheckedModeBanner: config.showDebugBanner,
          theme: ApolloTheme.light(),
          darkTheme: ApolloTheme.dark(),
          themeMode: toFlutterThemeMode(appearanceController.mode),
          home: _buildCurrentScreen(appInfo),
        );
      },
    );
  }

  Widget _buildCurrentScreen(AppInfo appInfo) {
    return switch (pairingController.state) {
      PairingWelcome() => WelcomeScreen(
        onStartPairing: pairingController.openScanner,
      ),
      PairingScanner(:final inlineError, :final isPairing) => PairingScanScreen(
        onClose: pairingController.cancelScanner,
        onSubmitCode: (code) =>
            unawaited(pairingController.submitPairingCode(code)),
        inlineError: inlineError,
        isPairing: isPairing,
        scannerViewBuilder: scannerViewBuilder,
      ),
      PairingExpired() => PairingExpiredScreen(
        onScanNewCode: pairingController.openScanner,
        onClose: pairingController.cancelScanner,
      ),
      PairingSuccess(:final gateway) => PairedScreen(
        gateway: gateway,
        onContinue: pairingController.continueAfterPairing,
      ),
      PairingRevoked() => PairingRevokedScreen(
        onPairAgain: pairingController.openScanner,
        onEraseConversations: () => unawaited(_unpairAndErase()),
      ),
      PairingVersionMismatchState(:final mismatch, :final pairedGateway) =>
        ProtocolVersionMismatchScreen(
          mismatch: mismatch,
          onRetry: pairedGateway != null
              ? () => unawaited(pairingController.recheckConnection())
              : pairingController.openScanner,
          onBack: pairedGateway != null
              ? () => unawaited(_unpairAndErase())
              : pairingController.cancelScanner,
        ),
      PairingReady(
        :final gateway,
        :final connectionStatus,
        :final statusDetail,
      ) =>
        ChatShell(
          appInfo: appInfo,
          appearanceController: appearanceController,
          chatController: chatController,
          gateway: gateway,
          connectionStatus: connectionStatus,
          statusDetail: statusDetail,
          onCheckConnection: () =>
              unawaited(pairingController.recheckConnection()),
          onUnpair: () => unawaited(_unpairAndErase()),
        ),
    };
  }
}
