import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/appearance/presentation/appearance_mode_selector.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:material_ui/material_ui.dart';

class HomePage extends StatelessWidget {
  const new({
    required this.appInfo,
    required this.appearanceController,
    super.key,
  });

  final AppInfo appInfo;
  final AppearanceController appearanceController;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ApolloHermesDot(connected: true),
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
            _AppearanceSection(controller: appearanceController),
            const SizedBox(height: 24),
            _AboutCard(paletteName: colors.paletteName),
          ],
        ),
      ),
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
        _InfoRow(label: 'Palette', value: paletteName),
        const _InfoRow(
          label: 'Command',
          value: 'hermes apollo pair',
          isMono: true,
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const new({required this.label, required this.value, this.isMono = false});

  final String label;
  final String value;
  final bool isMono;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final valueStyle = isMono
        ? ApolloTypography.mono(colors)
        : ApolloTypography.rowValue(colors);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: ApolloTypography.body(colors)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(value, textAlign: TextAlign.end, style: valueStyle),
          ),
        ],
      ),
    );
  }
}
