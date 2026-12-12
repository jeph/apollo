import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/appearance/presentation/appearance_mode_selector.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:material_ui/material_ui.dart';

class HomePage extends StatelessWidget {
  const new({
    required this.appInfo,
    required this.appearanceController,
    required this.gateway,
    required this.connectionStatus,
    required this.onCheckConnection,
    required this.onUnpair,
    this.statusDetail,
    super.key,
  });

  final AppInfo appInfo;
  final AppearanceController appearanceController;
  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final String? statusDetail;
  final VoidCallback onCheckConnection;
  final VoidCallback onUnpair;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final isConnected = connectionStatus == GatewayConnectionStatus.connected;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ApolloHermesDot(connected: isConnected),
            const SizedBox(width: 8),
            Text(appInfo.title),
          ],
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          children: [
            Text(appInfo.message, style: ApolloTypography.heading(colors)),
            const SizedBox(height: 8),
            Text(
              'Personal chat for your self-hosted Hermes agent.',
              style: ApolloTypography.subtitle(colors),
            ),
            const SizedBox(height: 24),
            _GatewayCard(
              gateway: gateway,
              connectionStatus: connectionStatus,
              statusDetail: statusDetail,
            ),
            const SizedBox(height: 24),
            _AppearanceSection(controller: appearanceController),
            const SizedBox(height: 24),
            _AboutCard(paletteName: colors.paletteName),
            const SizedBox(height: 24),
            ApolloButton(
              label: connectionStatus == GatewayConnectionStatus.connecting
                  ? 'Checking connection...'
                  : 'Check connection',
              variant: ApolloButtonVariant.soft,
              onPressed: connectionStatus == GatewayConnectionStatus.connecting
                  ? null
                  : onCheckConnection,
            ),
            const SizedBox(height: 8),
            ApolloButton(
              label: 'Unpair phone',
              variant: ApolloButtonVariant.danger,
              onPressed: onUnpair,
            ),
          ],
        ),
      ),
    );
  }
}

class _GatewayCard extends StatelessWidget {
  const new({
    required this.gateway,
    required this.connectionStatus,
    this.statusDetail,
  });

  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final String? statusDetail;

  String get _statusLabel => switch (connectionStatus) {
    GatewayConnectionStatus.connecting => 'Connecting...',
    GatewayConnectionStatus.connected => 'Connected',
    GatewayConnectionStatus.unreachable => 'Out of reach',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 8),
          child: Text('Gateway', style: ApolloTypography.sectionLabel(colors)),
        ),
        ApolloGroupedCard(
          rows: [
            ApolloInfoRow(label: 'Status', value: _statusLabel),
            ApolloInfoRow(
              label: 'Fingerprint',
              value: gateway.formattedFingerprint,
              isMono: true,
            ),
            ApolloInfoRow(
              label: 'Relay',
              value: gateway.relayHostLabel,
              isMono: true,
            ),
          ],
        ),
        if (statusDetail != null &&
            connectionStatus == GatewayConnectionStatus.unreachable) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(statusDetail!, style: ApolloTypography.caption(colors)),
          ),
        ],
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
          padding: const EdgeInsets.only(left: 12, bottom: 8),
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

class _AboutCard extends StatelessWidget {
  const new({required this.paletteName});

  final String paletteName;

  @override
  Widget build(BuildContext context) {
    return ApolloGroupedCard(
      rows: [
        ApolloInfoRow(label: 'Palette', value: paletteName),
        const ApolloInfoRow(
          label: 'Command',
          value: 'hermes apollo pair',
          isMono: true,
        ),
      ],
    );
  }
}
