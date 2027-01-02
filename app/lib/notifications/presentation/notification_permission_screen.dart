import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/pairing/presentation/desktop_pairing_screen.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

final class const NotificationPermissionScreen({
  required final Future<void> Function() onAllow,
  required final VoidCallback onSkip,
  super.key,
}) extends StatefulWidget {
  @override
  State<NotificationPermissionScreen> createState() =>
      _NotificationPermissionScreenState();
}

final class _NotificationPermissionScreenState()
    extends State<NotificationPermissionScreen> {
  var _requesting = false;

  Future<void> _allow() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      await widget.onAllow();
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  void _skip() {
    if (!_requesting) widget.onSkip();
  }

  @override
  Widget build(BuildContext context) {
    final choices = Column(
      children: [
        Semantics(
          button: true,
          enabled: !_requesting,
          liveRegion: _requesting,
          child: ApolloButton(
            label: 'Allow notifications',
            onPressed: _requesting ? null : _allow,
            icon: _requesting
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      color: context.apolloColors.accentInk,
                      strokeWidth: 2,
                      semanticsLabel: 'Requesting permission',
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 4),
        Semantics(
          button: true,
          enabled: !_requesting,
          child: ApolloButton(
            label: 'Not now',
            variant: ApolloButtonVariant.quiet,
            onPressed: _requesting ? null : _skip,
          ),
        ),
      ],
    );
    if (isDesktop) {
      return DesktopPairingLayout(
        child: Column(
          children: [
            const _PermissionExplanation(),
            const SizedBox(height: 28),
            choices,
          ],
        ),
      );
    }
    final height = MediaQuery.sizeOf(context).height;
    final top = (height - 752).clamp(24.0, 92.0);
    return Scaffold(
      body: SafeArea(
        child: PairingScreenBody(
          padding: EdgeInsets.fromLTRB(20, top, 20, 28),
          top: const _PermissionExplanation(),
          bottom: choices,
        ),
      ),
    );
  }
}

final class const _PermissionExplanation() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExcludeSemantics(child: _NotificationPreview()),
          const SizedBox(height: 46),
          Semantics(
            header: true,
            child: Text(
              'Let Hermes reach you',
              style: ApolloTypography.heading(colors),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Hermes can message you first: reminders, digests, finished tasks.',
            style: ApolloTypography.subtitle(colors),
          ),
          const SizedBox(height: 24),
          if (isDesktop) ...[
            const _Benefit("Arrives even with Apollo's window closed."),
            const SizedBox(height: 14),
            const _Benefit('Apollo must be running and connected to Hermes.'),
          ] else ...[
            const _Benefit('Arrives even when Apollo is closed.'),
            const SizedBox(height: 14),
            const _Benefit(
              'Previews are encrypted. Only this device can read them.',
            ),
          ],
        ],
      ),
    );
  }
}

final class const _Benefit(final String text) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(
            color: colors.accent,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.check, size: 14, color: colors.accentInk),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: ApolloTypography.body(colors))),
      ],
    );
  }
}

final class const _NotificationPreview() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final card = BoxDecoration(
      color: colors.raise,
      border: Border.all(color: colors.line),
      borderRadius: ApolloRadii.cardBorder,
    );
    return Stack(
      children: [
        for (final (top, inset) in [(4.0, 20.0), (16.0, 10.0)])
          Positioned(
            top: top,
            left: inset,
            right: inset,
            height: 76,
            child: DecoratedBox(decoration: card),
          ),
        Container(
          margin: const EdgeInsets.only(top: 30),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: card,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(
                  color: ApolloColors.mocha.accentInk,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: ApolloColors.mocha.line),
                ),
                child: Icon(
                  Icons.circle,
                  size: 20,
                  color: ApolloColors.mocha.accent,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Dinner on Saturday',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ApolloTypography.barTitle(colors)
                          .copyWith(fontSize: 15, height: 20 / 15),
                    ),
                    Text(
                      'Booked. Via Tessa on Saturday at 7:30 PM, '
                      'table for four.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ApolloTypography.rowValue(colors)
                          .copyWith(height: 20 / 15),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 13),
              Text('now', style: ApolloTypography.caption(colors)),
            ],
          ),
        ),
      ],
    );
  }
}
