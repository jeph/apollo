import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:material_ui/material_ui.dart';

class WelcomeScreen extends StatelessWidget {
  const new({required this.onStartPairing, super.key});

  final VoidCallback onStartPairing;

  static const List<String> _highlights = [
    'No account',
    'End-to-end encrypted',
    'Your own relay',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;

    return Scaffold(
      body: Stack(
        children: [
          Positioned(
            right: -150,
            top: -50,
            child: IgnorePointer(
              child: Container(
                width: 420,
                height: 420,
                decoration: BoxDecoration(
                  color: colors.accent,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: colors.halo, spreadRadius: 52)],
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 220),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Apollo',
                                  style: ApolloTypography.wordmark(colors),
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
                  ),
                );
              },
            ),
          ),
        ],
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
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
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
