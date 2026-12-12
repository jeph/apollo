import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

class WelcomeScreen extends StatelessWidget {
  const new({
    required this.onStartPairing,
    required this.appearanceController,
    super.key,
  });

  final AppearanceController appearanceController;

  final VoidCallback onStartPairing;

  static const List<String> _highlights = [
    'No account',
    'End-to-end encrypted',
    'Your own relay',
  ];

  void _openSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UnpairedSettingsScreen(appearanceController: appearanceController),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final diameter = (constraints.maxHeight - 440).clamp(64.0, 420.0);
          return SingleChildScrollView(
            child: Stack(
              children: [
                Positioned(
                  right: -diameter * .36,
                  top: -diameter * .12,
                  child: IgnorePointer(
                    child: Container(
                      width: diameter,
                      height: diameter,
                      decoration: BoxDecoration(
                        color: colors.accent,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: colors.halo,
                            spreadRadius: diameter * .12,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: _buildContent(context, diameter),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: ApolloRoundIconButton(
                      tooltip: 'Settings',
                      onPressed: () => _openSettings(context),
                      icon: const Icon(Icons.tune_rounded),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context, double diameter) {
    final colors = context.apolloColors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, diameter, 20, 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Apollo',
                      style: ApolloTypography.wordmark(colors),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'A direct line to your Hermes.',
                    style: ApolloTypography.lede(colors),
                  ),
                  const SizedBox(height: 22),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final label in _highlights)
                        _WelcomeChip(label: label),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            ApolloButton(
              label: 'Pair with Hermes',
              icon: const Icon(Icons.arrow_forward),
              onPressed: onStartPairing,
            ),
            const SizedBox(height: 14),
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: ApolloCommandHint(
                  prefix: 'Run ',
                  command: 'hermes apollo pair',
                  suffix:
                      ' where Hermes lives, then scan the code '
                      'it shows.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeChip extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 6, 13, 8),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Text(
        label,
        style: ApolloTypography.body(colors).copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: colors.ink2,
        ),
      ),
    );
  }
}
