import 'dart:async';

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_settings_screen.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/shared_content.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/notifications/domain/local_notifications.dart';
import 'package:apollo/notifications/domain/notification_service.dart';
import 'package:apollo/notifications/presentation/notification_permission_screen.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/desktop_pairing_screen.dart';
import 'package:apollo/pairing/presentation/paired_screen.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/pairing/presentation/pairing_error_screens.dart';
import 'package:apollo/pairing/presentation/pairing_scan_screen.dart';
import 'package:apollo/pairing/presentation/welcome_screen.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/free_parts.dart';
import 'package:apollo/shared/page_insets.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:apollo/updates/presentation/update_scope.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:material_ui/material_ui.dart';

class const ApolloApp({
  required final AppConfig config,
  required final AppearanceController appearanceController,
  required final PairingController pairingController,
  required final ChatController chatController,
  final SharedContentReceiver? sharedContentReceiver,
  final Future<NotificationService?>? notifications,
  final BubbleController? bubbles,
  final AssistantSettingsPorts? assistant,
  final AssistantController? assistantController,
  final UpdatePlatform? updates,
  final TransitionBuilder? windowBuilder,
  final PairingScannerViewBuilder? scannerViewBuilder,
  super.key,
}) extends StatefulWidget {
  @override
  State<ApolloApp> createState() => _ApolloAppState();
}

class _ApolloAppState()
    extends State<ApolloApp>
    with WidgetsBindingObserver, WindowStateObserver {
  bool _askingPermission = false;
  bool _viewingUpdates = false;
  bool _hasOutdatedPages = false;
  Future<List<void>>? _replacement;
  bool _erasing = false;
  NotificationService? _notifications;
  bool _hidden = false;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    final lifecycle = windowState;
    _hidden =
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused;
    widget.pairingController.addListener(_handlePairingStateChanged);
    widget.chatController.addListener(_checkPairing);
    widget.bubbles?.addListener(_onBubbleVisibility);
    _handlePairingStateChanged();
    if (lifecycle == AppLifecycleState.resumed) _requestLocalNetwork();
    unawaited(_loadNotifications());
  }

  void _requestLocalNetwork() =>
      unawaited(widget.pairingController.requestLocalNetwork());

  Future<void> _loadNotifications() async {
    final service = await widget.notifications;
    if (service == null) return;
    if (!mounted) {
      service.dispose();
      return;
    }
    service.setForeground(active: windowState == AppLifecycleState.resumed);
    if (service is LocalNotifications) {
      setState(() => _notifications = service);
    } else {
      _notifications = service;
    }
    _attachNotifications();
  }

  void _attachNotifications() {
    if (_erasing) return;
    if (widget.pairingController.state case PairingReady(:final gateway)) {
      _notifications?.attach(gateway, _openNotification);
    }
  }

  Future<void> _forgetNotifications(PairedGateway gateway) async {
    final service = await widget.notifications;
    await service?.forget(gateway);
  }

  @override
  void didChangeWindowState(AppLifecycleState state) {
    _notifications?.setForeground(active: state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) _requestLocalNetwork();
    final hidden =
        state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    if (hidden != _hidden) {
      setState(() => _hidden = hidden);
    }
  }

  @override
  void dispose() {
    widget.bubbles?.removeListener(_onBubbleVisibility);
    _notifications?.dispose();
    widget.sharedContentReceiver?.dispose();
    widget.pairingController.removeListener(_handlePairingStateChanged);
    widget.chatController.removeListener(_checkPairing);
    super.dispose();
  }

  void _checkPairing() {
    final chat = widget.chatController;
    if (_erasing || chat.connectionSnapshot.isConnected) return;
    if (chat.refusedDeviceId case final deviceId?) {
      widget.pairingController.markRevoked(deviceId: deviceId);
      return;
    }
    if (chat.versionMismatch case (:final deviceId, :final mismatch)?) {
      widget.pairingController.markVersionMismatch(
        deviceId: deviceId,
        mismatch: mismatch,
      );
    }
  }

  void _onBubbleVisibility() {
    final host = widget.bubbles;
    if (host == null ||
        !host.expanded ||
        widget.pairingController.state is PairingReady) {
      return;
    }
    unawaited(host.dismiss());
  }

  void _handlePairingStateChanged() {
    final state = widget.pairingController.state;
    if (state is PairingReady) {
      _attachNotifications();
      return;
    }
    if (state is PairingRevoked) {
      unawaited(widget.sharedContentReceiver?.clear());
    }
    if (state is PairingRevoked ||
        state is PairingWelcome ||
        state is PairingSuccess ||
        state is PairingVersionMismatchState) {
      unawaited(widget.bubbles?.disable());
      widget.assistantController?.unpair();
      unawaited(widget.assistant?.bubble.forgetChats());
    }
    _askingPermission = false;
    _notifications?.detach();
    if (state is PairingRevoked) unawaited(_forgetNotifications(state.gateway));
    _closePages();
  }

  void _closePages() {
    _hasOutdatedPages = _viewingUpdates;
    if (_viewingUpdates) return;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  void _openNotification(String id) {
    final gateway = widget.pairingController.currentGateway;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _erasing ||
          widget.pairingController.state is! PairingReady ||
          gateway != widget.pairingController.currentGateway) {
        return;
      }
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
      final chat = widget.chatController;
      if (id == inboxConversationId) {
        chat.openInbox();
      } else {
        chat.openConversation(id);
      }
      if (chat.connectionSnapshot.isConnected) {
        unawaited(chat.syncConversations());
      } else {
        unawaited(chat.reconnectNow());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _submitPairingCode(String code) async {
    final previous = widget.pairingController.currentGateway;
    final paired = await widget.pairingController.submitPairingCode(code);
    if (paired == null || previous == null || !mounted) return;
    _replacement = Future.wait<void>([
      _forgetNotifications(previous),
      if (widget.sharedContentReceiver case final receiver?) receiver.clear(),
      if (previous.mailboxId != paired.mailboxId)
        widget.chatController.clearLocalData(),
    ]);
    await _replacement;
    _replacement = null;
  }

  Future<void> _allowLocalNetwork(String code) async {
    final isAllowed = await widget.pairingController.openLocalNetworkSettings();
    if (isAllowed && mounted) await _submitPairingCode(code);
  }

  Future<void> _continue() async {
    await _replacement;
    final service = await widget.notifications;
    if (!mounted) return;
    if (service == null) {
      widget.pairingController.continueAfterPairing();
      return;
    }
    setState(() => _askingPermission = true);
  }

  Future<void> _allow(PairedGateway gateway) async {
    final allowed = await _notifications!.allow(gateway);
    if (!mounted || gateway != widget.pairingController.currentGateway) return;
    widget.pairingController.continueAfterPairing();
    if (!allowed) {
      ScaffoldMessenger.of(_navigatorKey.currentContext!).showSnackBar(
        const SnackBar(
          content: Text('Notifications are off. You can still use Apollo.'),
        ),
      );
    }
  }

  Future<void> _confirmUnpair() async {
    final context = _navigatorKey.currentContext!;
    if (await SettingsScreen.confirmUnpair(context)) await _unpairAndErase();
  }

  Future<void> _unpairAndErase() async {
    if (_erasing) return;
    _erasing = true;
    try {
      final gateway = widget.pairingController.currentGateway;
      await Future.wait<void>([
        if (gateway != null) _forgetNotifications(gateway),
        if (widget.bubbles case final bubbles?) bubbles.disable(),
        if (widget.sharedContentReceiver case final receiver?) receiver.clear(),
      ]);
      await widget.chatController.clearLocalData();
      await widget.pairingController.unpairAndReset();
    } finally {
      _erasing = false;
    }
  }

  Widget _watchFreeParts(BuildContext context, Widget child) {
    final keepFree = widget.assistantController?.keepFree;
    if (keepFree == null) return child;
    return FreePartsWatch(
      onChanged: (places) {
        final scale = View.of(context).devicePixelRatio;
        keepFree([
          for (final place in places)
            (
              left: place.left * scale,
              top: place.top * scale,
              right: place.right * scale,
              bottom: place.bottom * scale,
            ),
        ]);
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = ListenableBuilder(
      listenable: Listenable.merge([
        widget.appearanceController,
        widget.pairingController,
      ]),
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: widget.config.appName,
          debugShowCheckedModeBanner: widget.config.showDebugBanner,
          theme: ApolloTheme.light(),
          darkTheme: ApolloTheme.dark(),
          themeMode: toFlutterThemeMode(widget.appearanceController.mode),
          builder: (context, child) => _watchFreeParts(
            context,
            PageInsets(
              child: widget.windowBuilder?.call(context, child) ?? child!,
            ),
          ),
          home: _buildCurrentScreen(),
        );
      },
    );
    final gated = TickerMode(
      enabled: !_hidden,
      child: AmbientScope(child: app),
    );
    final updates = widget.updates;
    if (updates == null) return gated;
    return UpdateScope(
      updates: updates,
      onOpen: _openUpdates,
      onAvailable: _announceUpdate,
      child: gated,
    );
  }

  Future<void> _openUpdates() async {
    final navigator = _navigatorKey.currentState;
    if (navigator == null || _viewingUpdates) return;
    _viewingUpdates = true;
    try {
      await openUpdates(navigator);
    } finally {
      _viewingUpdates = false;
      if (_hasOutdatedPages) _closePages();
    }
  }

  void _announceUpdate(String version) {
    final context = _navigatorKey.currentContext;
    if (context == null || _viewingUpdates) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        persist: false,
        content: Text('Apollo $version is available.'),
        action: SnackBarAction(label: 'View', onPressed: _openUpdates),
      ),
    );
  }

  Widget _buildCurrentScreen() {
    return switch (widget.pairingController.state) {
      PairingWelcome() ||
      PairingEntry() ||
      PairingExpired() ||
      PairingRevoked() ||
      PairingVersionMismatchState() when isDesktop => DesktopPairingScreen(
        controller: widget.pairingController,
        onSubmitCode: _submitPairingCode,
        onErase: _unpairAndErase,
      ),
      PairingWelcome() => WelcomeScreen(
        appearanceController: widget.appearanceController,
        onStartPairing: widget.pairingController.startPairing,
      ),
      PairingEntry(:final inlineError, :final isPairing, :final blockedCode) =>
        PairingScanScreen(
          onClose: widget.pairingController.cancelPairing,
          onSubmitCode: (code) => unawaited(_submitPairingCode(code)),
          inlineError: inlineError,
          isPairing: isPairing,
          onOpenSettings: blockedCode == null
              ? null
              : () => unawaited(_allowLocalNetwork(blockedCode)),
          scannerViewBuilder: widget.scannerViewBuilder,
        ),
      PairingExpired() => PairingExpiredScreen(
        onScanNewCode: widget.pairingController.startPairing,
        onClose: widget.pairingController.cancelPairing,
      ),
      PairingSuccess(:final gateway) when _askingPermission =>
        NotificationPermissionScreen(
          onAllow: () => _allow(gateway),
          onSkip: widget.pairingController.continueAfterPairing,
        ),
      PairingSuccess(:final gateway) => PairedScreen(
        gateway: gateway,
        onContinue: _continue,
      ),
      PairingRevoked() => PairingRevokedScreen(
        onPairAgain: widget.pairingController.startPairing,
        onEraseConversations: () => unawaited(_unpairAndErase()),
      ),
      PairingVersionMismatchState(:final mismatch, :final pairedGateway) =>
        ProtocolVersionMismatchScreen(
          mismatch: mismatch,
          onRetry: pairedGateway != null
              ? widget.pairingController.retryAfterMismatch
              : widget.pairingController.startPairing,
          onBack: pairedGateway != null
              ? () => unawaited(_confirmUnpair())
              : widget.pairingController.cancelPairing,
        ),

      PairingReady(:final gateway) => ChatShell(
        notifications: switch (_notifications) {
          final LocalNotifications service => (
            service: service,
            onAllowed: _attachNotifications,
          ),
          _ => null,
        },
        bubbles: widget.bubbles,
        assistant: widget.assistant,
        assistantController: widget.assistantController,
        appearanceController: widget.appearanceController,
        chatController: widget.chatController,
        sharedContentReceiver: widget.sharedContentReceiver,
        gateway: gateway,
        onCheckConnection: () =>
            unawaited(widget.pairingController.recheckConnection()),
        onPairDifferentGateway: widget.pairingController.startPairing,
        onUnpair: () => unawaited(_unpairAndErase()),
      ),
    };
  }
}
