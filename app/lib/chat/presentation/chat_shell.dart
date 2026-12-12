import 'dart:async';

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/home/presentation/home_page.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:material_ui/material_ui.dart';

class ChatShell extends StatefulWidget {
  const new({
    required this.appInfo,
    required this.appearanceController,
    required this.chatController,
    required this.gateway,
    required this.connectionStatus,
    required this.onCheckConnection,
    required this.onUnpair,
    this.statusDetail,
    super.key,
  });

  final AppInfo appInfo;
  final AppearanceController appearanceController;
  final ChatController chatController;
  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final String? statusDetail;
  final VoidCallback onCheckConnection;
  final VoidCallback onUnpair;

  @override
  State<ChatShell> createState() => _ChatShellState();
}

class _ChatShellState extends State<ChatShell> {
  @override
  void initState() {
    super.initState();
    unawaited(_attachGateway(widget.gateway));
  }

  @override
  void didUpdateWidget(covariant ChatShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gateway.deviceId != widget.gateway.deviceId ||
        oldWidget.gateway.mailboxId != widget.gateway.mailboxId ||
        oldWidget.gateway.relayUri != widget.gateway.relayUri) {
      unawaited(_attachGateway(widget.gateway));
    }
  }

  @override
  void dispose() {
    unawaited(widget.chatController.detachGateway());
    super.dispose();
  }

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

  void _openSettingsPage(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => HomePage(
          appInfo: widget.appInfo,
          appearanceController: widget.appearanceController,
          gateway: widget.gateway,
          connectionStatus: widget.connectionStatus,
          statusDetail: widget.statusDetail,
          onCheckConnection: widget.onCheckConnection,
          onUnpair: () {
            Navigator.of(routeContext).pop();
            widget.onUnpair();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.chatController,
      builder: (context, _) {
        final activeId = widget.chatController.activeConversationId;
        if (activeId == null) {
          return NewConversationScreen(
            now: widget.chatController.now(),
            recentConversations: widget.chatController.conversations,
            onOpenMenu: () => _openSettingsPage(context),
            onOpenConversation: widget.chatController.openConversation,
            onSubmitMessage: widget.chatController.submitMessage,
            composerError: widget.chatController.composerError,
          );
        }

        return ConversationScreen(
          conversation: widget.chatController.activeConversation,
          timeline: widget.chatController.activeTimeline,
          streamingText: widget.chatController.activeStreamingText,
          isWorking: widget.chatController.isActiveConversationWorking,
          isStopping: widget.chatController.isActiveConversationStopping,
          onOpenMenu: () => _openSettingsPage(context),
          onStartNewConversation: widget.chatController.startNewConversation,
          onSubmitMessage: widget.chatController.submitMessage,
          onStopTurn: () async {
            await widget.chatController.stopActiveTurn();
          },
          composerError: widget.chatController.composerError,
        );
      },
    );
  }
}
