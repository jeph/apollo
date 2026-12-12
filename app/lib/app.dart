import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/home/domain/app_info_repository.dart';
import 'package:apollo/pairing/presentation/paired_screen.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/pairing/presentation/pairing_error_screens.dart';
import 'package:apollo/pairing/presentation/pairing_scan_screen.dart';
import 'package:apollo/pairing/presentation/welcome_screen.dart';
import 'package:material_ui/material_ui.dart';

class ApolloApp extends StatefulWidget {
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

  @override
  State<ApolloApp> createState() => _ApolloAppState();
}

class _ApolloAppState extends State<ApolloApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    widget.pairingController.addListener(_handlePairingStateChanged);
  }

  @override
  void didUpdateWidget(covariant ApolloApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pairingController != widget.pairingController) {
      oldWidget.pairingController.removeListener(_handlePairingStateChanged);
      widget.pairingController.addListener(_handlePairingStateChanged);
    }
  }

  @override
  void dispose() {
    widget.pairingController.removeListener(_handlePairingStateChanged);
    super.dispose();
  }

  void _handlePairingStateChanged() {
    if (widget.pairingController.state is! PairingReady) {
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
  }

  Future<void> _submitPairingCode(String code) async {
    final previousMailboxId =
        widget.pairingController.currentGateway?.mailboxId;
    final paired = await widget.pairingController.submitPairingCode(code);
    if (paired != null &&
        previousMailboxId != null &&
        previousMailboxId != paired.mailboxId) {
      await widget.chatController.clearLocalData();
    }
  }

  Future<void> _unpairAndErase() async {
    await widget.chatController.clearLocalData();
    await widget.pairingController.unpairAndReset();
  }

  @override
  Widget build(BuildContext context) {
    final appInfo = widget.appInfoRepository.load();

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.appearanceController,
        widget.pairingController,
      ]),
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: appInfo.title,
          debugShowCheckedModeBanner: widget.config.showDebugBanner,
          theme: ApolloTheme.light(),
          darkTheme: ApolloTheme.dark(),
          themeMode: toFlutterThemeMode(widget.appearanceController.mode),
          home: _buildCurrentScreen(),
        );
      },
    );
  }

  Widget _buildCurrentScreen() {
    return switch (widget.pairingController.state) {
      PairingWelcome() => WelcomeScreen(
        onStartPairing: widget.pairingController.openScanner,
      ),
      PairingScanner(:final inlineError, :final isPairing) => PairingScanScreen(
        onClose: widget.pairingController.cancelScanner,
        onSubmitCode: (code) => unawaited(_submitPairingCode(code)),
        inlineError: inlineError,
        isPairing: isPairing,
        scannerViewBuilder: widget.scannerViewBuilder,
      ),
      PairingExpired() => PairingExpiredScreen(
        onScanNewCode: widget.pairingController.openScanner,
        onClose: widget.pairingController.cancelScanner,
      ),
      PairingSuccess(:final gateway) => PairedScreen(
        gateway: gateway,
        onContinue: widget.pairingController.continueAfterPairing,
      ),
      PairingRevoked() => PairingRevokedScreen(
        onPairAgain: widget.pairingController.openScanner,
        onEraseConversations: () => unawaited(_unpairAndErase()),
      ),
      PairingVersionMismatchState(:final mismatch, :final pairedGateway) =>
        ProtocolVersionMismatchScreen(
          mismatch: mismatch,
          onRetry: pairedGateway != null
              ? () => unawaited(widget.pairingController.recheckConnection())
              : widget.pairingController.openScanner,
          onBack: pairedGateway != null
              ? () => unawaited(_unpairAndErase())
              : widget.pairingController.cancelScanner,
        ),

      PairingReady(
        :final gateway,
        :final connectionStatus,
        :final statusDetail,
      ) =>
        ChatShell(
          appearanceController: widget.appearanceController,
          chatController: widget.chatController,
          gateway: gateway,
          connectionStatus: connectionStatus,
          statusDetail: statusDetail,
          onCheckConnection: () =>
              unawaited(widget.pairingController.recheckConnection()),
          onPairDifferentGateway: widget.pairingController.openScanner,
          onUnpair: () => unawaited(_unpairAndErase()),
        ),
    };
  }
}
