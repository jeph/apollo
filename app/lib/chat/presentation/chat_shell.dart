import 'dart:async';

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

typedef _GatewaySnapshot = ({
  PairedGateway gateway,
  GatewayConnectionStatus status,
  String? statusDetail,
});

class ChatShell extends StatefulWidget {
  const new({
    required this.appearanceController,
    required this.chatController,
    required this.gateway,
    required this.connectionStatus,
    required this.onCheckConnection,
    required this.onPairDifferentGateway,
    required this.onUnpair,
    this.statusDetail,
    super.key,
  });

  final AppearanceController appearanceController;
  final ChatController chatController;
  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final String? statusDetail;
  final VoidCallback onCheckConnection;
  final VoidCallback onPairDifferentGateway;
  final VoidCallback onUnpair;

  @override
  State<ChatShell> createState() => _ChatShellState();
}

class _ChatShellState extends State<ChatShell> with WidgetsBindingObserver {
  late final ValueNotifier<_GatewaySnapshot> _gatewaySnapshot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _gatewaySnapshot = ValueNotifier<_GatewaySnapshot>(_currentSnapshot());
    unawaited(_attachGateway(widget.gateway));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !widget.chatController.connectionSnapshot.isConnected) {
      unawaited(widget.chatController.reconnectNow());
    }
  }

  @override
  void didUpdateWidget(covariant ChatShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _currentSnapshot();
    if (next != _gatewaySnapshot.value) {
      scheduleMicrotask(() {
        if (mounted) {
          _gatewaySnapshot.value = _currentSnapshot();
        }
      });
    }
    if (oldWidget.gateway.deviceId != widget.gateway.deviceId ||
        oldWidget.gateway.mailboxId != widget.gateway.mailboxId ||
        oldWidget.gateway.relayUri != widget.gateway.relayUri) {
      unawaited(_attachGateway(widget.gateway));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gatewaySnapshot.dispose();
    unawaited(widget.chatController.detachGateway());
    super.dispose();
  }

  _GatewaySnapshot _currentSnapshot() => (
    gateway: widget.gateway,
    status: widget.connectionStatus,
    statusDetail: widget.statusDetail,
  );

  Future<void> _attachGateway(PairedGateway gateway) {
    return widget.chatController.attachGateway(
      ChatGatewayTarget(
        relayUri: gateway.relayUri,
        mailboxId: gateway.mailboxId,
        deviceId: gateway.deviceId,
        deviceSecret: gateway.deviceSecret,
        pluginPublicKey: gateway.pluginPublicKey,
      ),
    );
  }

  void _openConversations(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => ConversationsScreen(
          chatController: widget.chatController,
          onOpenInbox: () {
            widget.chatController.openInbox();
            Navigator.of(routeContext).pop();
          },
          onSelectConversation: (conversationId) {
            widget.chatController.openConversation(conversationId);
            Navigator.of(routeContext).pop();
          },
          onStartNewConversation: () {
            widget.chatController.startNewConversation();
            Navigator.of(routeContext).pop();
          },
          onOpenSettings: () => _openSettings(routeContext),
        ),
      ),
    );
  }

  void _popToRootThen(BuildContext routeContext, VoidCallback action) {
    Navigator.of(routeContext).popUntil((route) => route.isFirst);
    action();
  }

  void _openSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => ValueListenableBuilder<_GatewaySnapshot>(
          valueListenable: _gatewaySnapshot,
          builder: (context, snapshot, _) => SettingsScreen(
            appearanceController: widget.appearanceController,
            gateway: snapshot.gateway,
            connectionStatus: snapshot.status,
            statusDetail: snapshot.statusDetail,
            onCheckConnection: () {
              widget.onCheckConnection();
              unawaited(widget.chatController.reconnectNow());
            },
            onPairDifferentGateway: () =>
                _popToRootThen(routeContext, widget.onPairDifferentGateway),
            onUnpair: () => _popToRootThen(routeContext, widget.onUnpair),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NoticeHost(
      key: ObjectKey(widget.chatController),
      controller: widget.chatController,
      child: ListenableBuilder(
        listenable: widget.chatController,
        builder: (context, _) {
          final controller = widget.chatController;
          if (controller.showingInbox) {
            return InboxScreen(
              cards: controller.inboxCards,
              now: controller.now(),
              onOpenMenu: () => _openConversations(context),
              onStartNewConversation: controller.startNewConversation,
              onOpenCard: controller.openInboxCard,
              onRead: (throughId) =>
                  unawaited(controller.markInboxRead(throughId)),
            );
          }
          final activeId = controller.activeConversationId;
          final card = controller.activeInboxCard;
          if (activeId == null && card == null) {
            return NewConversationScreen(
              now: widget.chatController.now(),
              recentConversations: widget.chatController.conversations,
              slashCommands: widget.chatController.slashCommands,
              connectionSnapshot: widget.chatController.connectionSnapshot,
              onOpenMenu: () => _openConversations(context),
              onOpenConversation: widget.chatController.openConversation,
              onSubmitMessage: widget.chatController.submitMessage,
              composerError: widget.chatController.composerError,
            );
          }

          return ConversationScreen(
            key: ValueKey<Object?>(activeId ?? card?.cardId),
            inboxCard: card,
            now: controller.now(),
            conversation: widget.chatController.activeConversation,
            timeline: widget.chatController.activeTimeline,
            connectionSnapshot: widget.chatController.connectionSnapshot,
            streamingText: widget.chatController.activeStreamingText,
            liveActivitySteps: widget.chatController.activeLiveActivitySteps,
            slashCommands: widget.chatController.slashCommands,
            activePrompt: widget.chatController.activePrompt,
            isRespondingToPrompt:
                widget.chatController.isActivePromptResponding,
            promptError: widget.chatController.promptError,
            failedTurn: widget.chatController.activeFailedTurn,
            isWorking: widget.chatController.isActiveConversationWorking,
            isStopping: widget.chatController.isActiveConversationStopping,
            isLoadingOlderHistory: widget.chatController.isLoadingOlderHistory,
            canLoadOlderHistory: widget.chatController.canLoadOlderHistory,
            onLoadOlderHistory: widget.chatController.loadOlderHistory,
            onOpenMenu: () => _openConversations(context),
            onStartNewConversation: widget.chatController.startNewConversation,
            onSubmitMessage: widget.chatController.submitMessage,
            onStopTurn: () async {
              await widget.chatController.stopActiveTurn();
            },
            onRespondToPrompt: widget.chatController.respondToActivePrompt,
            onRetryOutboxMessage: widget.chatController.retryOutboxMessage,
            onRetryFailedTurn: widget.chatController.retryActiveFailedTurn,
            composerError: widget.chatController.composerError,
          );
        },
      ),
    );
  }
}
