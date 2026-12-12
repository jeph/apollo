import 'dart:async';

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/overlay/presentation/bubble_layer.dart';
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
    this.bubbles,
    super.key,
  });

  final AppearanceController appearanceController;
  final ChatController chatController;
  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final String? statusDetail;
  final BubbleController? bubbles;
  final VoidCallback onCheckConnection;
  final VoidCallback onPairDifferentGateway;
  final VoidCallback onUnpair;

  @override
  State<ChatShell> createState() => _ChatShellState();
}

class _ChatShellState extends State<ChatShell> with WidgetsBindingObserver {
  late final ValueNotifier<_GatewaySnapshot> _gatewaySnapshot;
  bool _phone = true;
  bool _sidebar = false;
  bool _defaultSplit = false;
  MaterialPageRoute<void>? _listRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final phone = media.size.width < ChatWorkspace.sidebarBreakpoint;
    final split =
        !phone &&
        (media.size.width >= ChatWorkspace.splitBreakpoint ||
            ChatWorkspace.fold(media) != null);
    if (_phone == phone && _defaultSplit == split) return;
    _phone = phone;
    _defaultSplit = split;
    final route = _listRoute;
    _sidebar = split || (!phone && route != null);
    if (!phone && route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_phone && route.isActive) {
          route.navigator?.removeRoute(route);
        }
      });
    }
  }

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
    if (!_phone) {
      setState(() => _sidebar = true);
      return;
    }
    final route = MaterialPageRoute<void>(
      builder: (context) => _conversations(context, sidebar: false),
    );
    _listRoute = route;
    unawaited(
      Navigator.of(context).push(route).whenComplete(() {
        if (_listRoute == route) _listRoute = null;
      }),
    );
  }

  Widget _conversations(BuildContext context, {required bool sidebar}) {
    void select(VoidCallback open) {
      FocusScope.of(context).unfocus();
      open();
      if (!sidebar) Navigator.of(context).pop();
    }

    final controller = widget.chatController;
    return ConversationsScreen(
      chatController: controller,
      onOpenInbox: () => select(controller.openInbox),
      onSelectConversation: (id) =>
          select(() => controller.openConversation(id)),
      onStartNewConversation: () => select(controller.startNewConversation),
      onOpenSettings: () => _openSettings(context),
      onCollapseSidebar: sidebar
          ? () => setState(() => _sidebar = false)
          : null,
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
            bubbles: widget.bubbles,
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
    final workspace = ChatWorkspace(
      sidebar: _sidebar ? _conversations(context, sidebar: true) : null,
      child: ListenableBuilder(
        listenable: widget.chatController,
        builder: (context, _) => _buildPane(context),
      ),
    );
    final bubbles = widget.bubbles;
    if (bubbles != null) {
      return BubbleLayer(
        key: ValueKey(widget.gateway.deviceId),
        controller: bubbles,
        primary: widget.chatController,
        child: workspace,
      );
    }
    return NoticeHost(
      key: ObjectKey(widget.chatController),
      controller: widget.chatController,
      child: workspace,
    );
  }

  Widget _buildPane(BuildContext context) {
    final controller = widget.chatController;
    if (controller.showingInbox) {
      return InboxScreen(
        cards: controller.inboxCards,
        now: controller.now(),
        onOpenMenu: () => _openConversations(context),
        onStartNewConversation: controller.startNewConversation,
        onOpenCard: controller.openInboxCard,
        onRead: (throughId) => unawaited(controller.markInboxRead(throughId)),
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

    return ConversationScreen.fromController(
      controller: controller,
      onOpenMenu: () => _openConversations(context),
    );
  }
}
