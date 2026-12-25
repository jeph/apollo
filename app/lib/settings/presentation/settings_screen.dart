import 'dart:async';

import 'package:apollo/agent/presentation/agent_name_entry.dart';
import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/appearance/presentation/appearance_mode_selector.dart';
import 'package:apollo/assistant/presentation/assistant_settings_screen.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/config/presentation/copy_logs_button.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:material_ui/material_ui.dart';

class SettingsLinks extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Wrap(
      alignment: WrapAlignment.center,
      children: [
        const CopyLogsButton(),
        TextButton(
          onPressed: () => showLicensePage(context: context),
          child: Text(
            'Licenses',
            style: ApolloTypography.quietButtonLabel(context.apolloColors.ink2),
          ),
        ),
      ],
    ),
  );
}

class UnpairedSettingsScreen extends StatelessWidget {
  const new({required this.appearanceController, super.key});

  final AppearanceController appearanceController;

  @override
  Widget build(BuildContext context) => _SettingsScaffold(
    children: [
      _AppearanceSection(controller: appearanceController),
      const UpdatesEntry(),
      const SettingsLinks(),
    ],
  );
}

class SettingsScreen extends StatelessWidget {
  const new({
    required this.appearanceController,
    required this.gateway,
    required this.connection,
    required this.onCheckConnection,
    required this.onPairDifferentGateway,
    required this.onUnpair,
    this.bubbles,
    this.assistant,
    super.key,
  });

  final AppearanceController appearanceController;
  final PairedGateway gateway;
  final ChatConnectionSnapshot connection;
  final BubbleController? bubbles;
  final AssistantSettingsPorts? assistant;
  final VoidCallback onCheckConnection;
  final VoidCallback onPairDifferentGateway;
  final VoidCallback onUnpair;

  static Future<bool> confirmUnpair(BuildContext context) async {
    final device = isDesktop ? 'computer' : 'phone';
    final colors = context.apolloColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: isDesktop,
        backgroundColor: colors.raise,
        shape: const RoundedRectangleBorder(
          borderRadius: ApolloRadii.dialogBorder,
        ),
        title: Text(
          'Unpair this $device?',
          style: ApolloTypography.title(colors),
        ),
        content: Text(
          'Local conversation history and gateway credentials will be erased '
          'from this $device.',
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
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return _SettingsScaffold(
      children: [
        _HermesGatewaySection(
          gateway: gateway,
          connection: connection,
          onCheckConnection: onCheckConnection,
        ),
        _AppearanceSection(controller: appearanceController),
        const AgentNameEntry(),
        if (bubbles case final controller?)
          _BubbleSection(controller: controller),
        if (assistant case final ports?) _AssistantEntry(ports: ports),
        const UpdatesEntry(),
        const SizedBox(height: 22),
        if (isDesktop)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 8),
            child: Text(
              'This computer',
              style: ApolloTypography.sectionLabel(colors),
            ),
          ),
        ApolloButton(
          label: 'Pair a different Hermes',
          variant: ApolloButtonVariant.soft,
          onPressed: onPairDifferentGateway,
        ),
        const SizedBox(height: 6),
        ApolloButton(
          label: isDesktop ? 'Unpair this computer' : 'Unpair this phone',
          variant: ApolloButtonVariant.danger,
          onPressed: () async {
            if (await confirmUnpair(context) && context.mounted) onUnpair();
          },
        ),
        if (connection case ChatConnectionSnapshot(
          state: ChatGatewayConnectionState.disconnected,
          detail: final detail?,
        )) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              detail,
              style: ApolloTypography.caption(colors),
              textAlign: TextAlign.center,
            ),
          ),
        ],
        const SettingsLinks(),
      ],
    );
  }
}

class _SettingsScaffold extends StatelessWidget {
  const new({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (isDesktop) {
      final colors = context.apolloColors;
      return Dialog(
        insetPadding: const EdgeInsets.all(22),
        constraints: const BoxConstraints(maxWidth: 430),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Settings',
                      style: ApolloTypography.title(colors),
                    ),
                  ),
                  ApolloRoundIconButton(
                    tooltip: 'Close',
                    transparent: true,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              ...children,
            ],
          ),
        ),
      );
    }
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

class _AssistantEntry extends StatelessWidget {
  const new({required this.ports});

  final AssistantSettingsPorts ports;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Material(
        color: colors.sunk,
        borderRadius: ApolloRadii.cardBorder,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text('Assistant', style: ApolloTypography.body(colors)),
          subtitle: Text(
            'Ask ${context.agentName} from any app',
            style: ApolloTypography.caption(colors),
          ),
          trailing: Icon(Icons.chevron_right_rounded, color: colors.ink2),
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => AssistantSettingsScreen(ports: ports),
            ),
          ),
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
            ? 'Leave Apollo to see the bubble. Flick it left or right to '
                  'switch sides.'
            : 'Turn on “Display over other apps” for Apollo in Android '
                  'settings to chat over other apps.';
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
    required this.connection,
    required this.onCheckConnection,
  });

  final PairedGateway gateway;
  final ChatConnectionSnapshot connection;
  final VoidCallback onCheckConnection;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final (statusLabel, dotStyle, onCheck) = switch (connection.state) {
      ChatGatewayConnectionState.connected => (
        'Online',
        ApolloHermesDotStyle.accent,
        onCheckConnection,
      ),
      ChatGatewayConnectionState.disconnected when connection.isUnreachable => (
        'Out of reach',
        ApolloHermesDotStyle.outline,
        onCheckConnection,
      ),
      _ => ('Connecting...', ApolloHermesDotStyle.muted, null),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
          child: Text('Hermes', style: ApolloTypography.sectionLabel(colors)),
        ),
        if (isDesktop)
          DesktopGatewayCard(
            gateway: gateway,
            status: (label: statusLabel, dotStyle: dotStyle, onCheck: onCheck),
          )
        else
          ApolloGroupedCard(
            rows: [
              ApolloInfoRow(
                label: 'Status',
                value: statusLabel,
                isMono: true,
                valueLeading: ApolloHermesDot(style: dotStyle),
                onTap: onCheck,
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
