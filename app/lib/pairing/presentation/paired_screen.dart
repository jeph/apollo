import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/presentation/desktop_pairing_screen.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

class PairedScreen extends StatelessWidget {
  const new({required this.gateway, required this.onContinue, super.key});

  final PairedGateway gateway;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final top = Column(
      children: [
        const SizedBox(height: 24),
        const ApolloStatusDisc(icon: Icons.check),
        const SizedBox(height: 40),
        PairingHeaderBlock(
          title: 'Paired with Hermes',
          subtitle: isDesktop
              ? 'This computer and your Hermes now share a private line.'
              : 'This phone and your Hermes now share a private line.',
        ),
        const SizedBox(height: 30),
        if (isDesktop)
          DesktopGatewayCard(gateway: gateway)
        else
          ApolloGroupedCard(
            rows: [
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
                value: 'End to end · Noise',
                isMono: true,
              ),
            ],
          ),
      ],
    );
    if (isDesktop) {
      return DesktopPairingLayout(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            const SizedBox(height: 28),
            FilledButton(
              autofocus: true,
              onPressed: onContinue,
              child: const Text('Continue'),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: PairingScreenBody(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 28),
          top: top,
          bottom: ApolloButton(label: 'Continue', onPressed: onContinue),
        ),
      ),
    );
  }
}
