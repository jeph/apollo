import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/appearance/presentation/appearance_mode_selector.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:material_ui/material_ui.dart';

class UnpairedSettingsScreen extends StatelessWidget {
  const new({required this.appearanceController, super.key});

  final AppearanceController appearanceController;

  @override
  Widget build(BuildContext context) => _SettingsScaffold(
    children: [
      _AppearanceSection(controller: appearanceController),
      const UpdatesEntry(),
    ],
  );
}

class SettingsScreen extends StatelessWidget {
  const new({
    required this.appearanceController,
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
  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final BubbleController? bubbles;
  final String? statusDetail;
  final VoidCallback onCheckConnection;
  final VoidCallback onPairDifferentGateway;
  final VoidCallback onUnpair;

  Future<void> _confirmUnpair(BuildContext context) async {
    final colors = context.apolloColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.raise,
        shape: const RoundedRectangleBorder(
          borderRadius: ApolloRadii.dialogBorder,
        ),
        title: Text(
          'Unpair this phone?',
          style: ApolloTypography.title(colors),
        ),
        content: Text(
          'Local conversation history and gateway credentials will be erased '
          'from this phone.',
          style: ApolloTypography.rowValue(colors),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Cancel',
              style: ApolloTypography.quietButtonLabel(colors.ink2),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'Unpair',
              style: ApolloTypography.quietButtonLabel(colors.alert)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      onUnpair();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return _SettingsScaffold(
      children: [
        _HermesGatewaySection(
          gateway: gateway,
          connectionStatus: connectionStatus,
          statusDetail: statusDetail,
          onCheckConnection: onCheckConnection,
        ),
        _AppearanceSection(controller: appearanceController),
        if (bubbles case final controller?)
          _BubbleSection(controller: controller),
        const UpdatesEntry(),
        const SizedBox(height: 22),
        ApolloButton(
          label: 'Pair a different Hermes',
          variant: ApolloButtonVariant.soft,
          onPressed: onPairDifferentGateway,
        ),
        const SizedBox(height: 6),
        ApolloButton(
          label: 'Unpair this phone',
          variant: ApolloButtonVariant.danger,
          onPressed: () => unawaited(_confirmUnpair(context)),
        ),
        if (statusDetail != null &&
            connectionStatus == GatewayConnectionStatus.unreachable) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              statusDetail!,
              style: ApolloTypography.caption(colors),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ],
    );
  }
}

class _SettingsScaffold extends StatelessWidget {
  const new({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _SettingsTopBar(onBack: () => Navigator.of(context).pop()),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  14,
                  0,
                  14,
                  MediaQuery.paddingOf(context).bottom + 24,
                ),
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BubbleSection extends StatelessWidget {
  const new({required this.controller});

  final BubbleController controller;

  void _toggle() {
    unawaited(controller.enabled ? controller.disable() : controller.enable());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final description = controller.enabled
            ? 'Tap the Apollo bubble to chat over other apps.'
            : 'Turn on “Display over other apps” for Apollo in Android '
                  'settings to keep the bubble on screen.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 22),
            Material(
              color: colors.sunk,
              borderRadius: ApolloRadii.cardBorder,
              clipBehavior: Clip.antiAlias,
              child: MergeSemantics(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(
                    'Chat bubbles',
                    style: ApolloTypography.body(colors),
                  ),
                  onTap: _toggle,
                  trailing: ApolloSwitch(
                    value: controller.enabled,
                    onChanged: (_) => _toggle(),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(
                controller.error ?? description,
                style: ApolloTypography.caption(colors).copyWith(
                  color: controller.error == null ? colors.ink2 : colors.alert,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SettingsTopBar extends StatelessWidget {
  const new({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            ApolloRoundIconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Center(
                child: Text(
                  'Settings',
                  style: ApolloTypography.barTitle(colors),
                ),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }
}

class _HermesGatewaySection extends StatelessWidget {
  const new({
    required this.gateway,
    required this.connectionStatus,
    required this.onCheckConnection,
    this.statusDetail,
  });

  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final String? statusDetail;
  final VoidCallback onCheckConnection;

  String get _statusLabel => switch (connectionStatus) {
    GatewayConnectionStatus.connecting => 'Connecting...',
    GatewayConnectionStatus.connected => 'Online',
    GatewayConnectionStatus.unreachable => 'Out of reach',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final isConnected = connectionStatus == GatewayConnectionStatus.connected;
    final isConnecting = connectionStatus == GatewayConnectionStatus.connecting;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
          child: Text('Hermes', style: ApolloTypography.sectionLabel(colors)),
        ),
        ApolloGroupedCard(
          rows: [
            ApolloInfoRow(
              label: 'Status',
              value: _statusLabel,
              isMono: true,
              valueLeading: ApolloHermesDot(connected: isConnected),
              onTap: isConnecting ? null : onCheckConnection,
            ),
            ApolloInfoRow(
              label: 'Gateway',
              value: gateway.formattedFingerprint,
              isMono: true,
            ),
            ApolloInfoRow(
              label: 'Relay',
              value: gateway.relayHostLabel,
              isMono: true,
            ),
            const ApolloInfoRow(
              label: 'Encryption',
              value: 'End to end · post-quantum',
              isMono: true,
            ),
          ],
        ),
      ],
    );
  }
}

class _AppearanceSection extends StatelessWidget {
  const new({required this.controller});

  final AppearanceController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
          child: Text(
            'Appearance',
            style: ApolloTypography.sectionLabel(colors),
          ),
        ),
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return AppearanceModeSelector(
              selected: controller.mode,
              onChanged: (mode) => unawaited(controller.setMode(mode)),
            );
          },
        ),
      ],
    );
  }
}
