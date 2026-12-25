import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:apollo/updates/presentation/update_scope.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:material_ui/material_ui.dart';

class PairingExpiredScreen extends StatelessWidget {
  const new({required this.onScanNewCode, required this.onClose, super.key});

  final VoidCallback onScanNewCode;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return PairingDarkSurface(
      child: Column(
        children: [
          PairingCameraTopBar(onClose: onClose),
          Expanded(
            child: PairingScreenBody(
              top: const Column(
                children: [
                  SizedBox(height: 24),
                  ApolloStatusDisc(
                    icon: Icons.schedule,
                    tone: ApolloStatusDiscTone.quiet,
                    onDarkCamera: true,
                  ),
                  SizedBox(height: 48),
                  PairingHeaderBlock(
                    title: 'This code has expired',
                    subtitle:
                        'A pairing code lasts a few minutes and works once.',
                    onDarkCamera: true,
                  ),
                ],
              ),
              bottom: Column(
                children: [
                  ApolloButton(
                    label: 'Scan a new code',
                    onPressed: onScanNewCode,
                  ),
                  const SizedBox(height: 14),
                  const ApolloCommandHint(
                    prefix: 'Run ',
                    command: 'hermes apollo pair',
                    suffix: ' again to get one.',
                    onDarkCamera: true,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PairingRevokedScreen extends StatelessWidget {
  const new({
    required this.onPairAgain,
    required this.onEraseConversations,
    super.key,
  });

  final VoidCallback onPairAgain;
  final VoidCallback onEraseConversations;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: PairingScreenBody(
          padding: const EdgeInsets.fromLTRB(20, 48, 20, 28),
          top: const Column(
            children: [
              SizedBox(height: 40),
              ApolloStatusDisc(
                icon: Icons.close,
                tone: ApolloStatusDiscTone.alert,
              ),
              SizedBox(height: 48),
              PairingHeaderBlock(
                title: 'This phone is no longer paired',
                subtitle:
                    'Your Hermes stopped accepting it. It may have been '
                    'removed on the Hermes machine.',
              ),
            ],
          ),
          bottom: Column(
            children: [
              ApolloButton(label: 'Pair again', onPressed: onPairAgain),
              const SizedBox(height: 6),
              ApolloButton(
                label: 'Erase conversations on this phone',
                variant: ApolloButtonVariant.danger,
                onPressed: onEraseConversations,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProtocolVersionMismatchScreen extends StatelessWidget {
  const new({
    required this.mismatch,
    required this.onRetry,
    this.onBack,
    super.key,
  });

  final ProtocolMismatch mismatch;
  final VoidCallback onRetry;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final title = mismatch.pluginIsNewer
        ? 'Update Apollo to keep talking'
        : 'Update your Hermes plugin';
    final subtitle = mismatch.pluginIsNewer
        ? 'Your Hermes speaks a newer version than this app understands.'
        : 'This app speaks a newer version than your Hermes plugin supports.';
    final updates = mismatch.pluginIsNewer
        ? UpdateScope.maybeOf(context)
        : null;

    return Scaffold(
      body: SafeArea(
        child: PairingScreenBody(
          top: Column(
            children: [
              const SizedBox(height: 40),
              const ApolloStatusDisc(
                icon: Icons.arrow_upward,
                tone: ApolloStatusDiscTone.quiet,
              ),
              const SizedBox(height: 48),
              PairingHeaderBlock(title: title, subtitle: subtitle),
            ],
          ),
          bottom: Column(
            children: [
              ApolloGroupedCard(
                rows: [
                  ApolloInfoRow(
                    label: 'This app',
                    value: 'protocol ${mismatch.appProtocolVersion}',
                    isMono: true,
                  ),
                  ApolloInfoRow(
                    label: 'Hermes plugin',
                    value: 'protocol ${mismatch.pluginProtocolVersion}',
                    isMono: true,
                  ),
                ],
              ),
              const UpdatesEntry(),
              const SizedBox(height: 14),
              ApolloButton(
                label: 'Check again',
                onPressed: () {
                  updates?.run(UpdateAction.check);
                  onRetry();
                },
              ),
              if (onBack != null) ...[
                const SizedBox(height: 6),
                ApolloButton(
                  label: 'Back',
                  variant: ApolloButtonVariant.quiet,
                  onPressed: onBack,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
