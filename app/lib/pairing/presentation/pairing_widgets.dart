import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:material_ui/material_ui.dart';

final Color pairingCameraBackground = ApolloColors.mocha.accentInk;
const Color pairingCameraButtonBackground = Color(0x1AFFFFFF);

enum ApolloStatusDiscTone { accent, quiet, alert }

class PairingDarkSurface extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: pairingCameraBackground,
        extensions: const [ApolloColors.mocha],
      ),
      child: Scaffold(
        backgroundColor: pairingCameraBackground,
        body: SafeArea(child: child),
      ),
    );
  }
}

class PairingCameraTopBar extends StatelessWidget {
  const new({required this.onClose, super.key});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    const colors = ApolloColors.mocha;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Tooltip(
              message: 'Close',
              child: SizedBox(
                width: 40,
                height: 40,
                child: Material(
                  color: pairingCameraButtonBackground,
                  shape: const CircleBorder(),
                  child: ApolloInkWell(
                    onTap: onClose,
                    customBorder: const CircleBorder(),
                    child: Center(
                      child: Icon(Icons.close, size: 22, color: colors.ink),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                'Pair with Hermes',
                textAlign: TextAlign.center,
                style: ApolloTypography.barTitle(colors),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }
}

class PairingScreenBody extends StatelessWidget {
  const new({
    required this.top,
    required this.bottom,
    this.padding = const EdgeInsets.fromLTRB(20, 48, 20, 32),
    super.key,
  });

  final Widget top;
  final Widget bottom;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: padding,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  top,
                  Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: bottom,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class PairingHeaderBlock extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    this.onDarkCamera = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool onDarkCamera;

  @override
  Widget build(BuildContext context) {
    final colors = onDarkCamera ? ApolloColors.mocha : context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: ApolloTypography.heading(colors),
          ),
          const SizedBox(height: 10),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: ApolloTypography.subtitle(colors),
          ),
        ],
      ),
    );
  }
}

class ApolloStatusDisc extends StatelessWidget {
  const new({
    required this.icon,
    this.tone = ApolloStatusDiscTone.accent,
    this.onDarkCamera = false,
    super.key,
  });

  final IconData icon;
  final ApolloStatusDiscTone tone;
  final bool onDarkCamera;

  @override
  Widget build(BuildContext context) {
    final colors = onDarkCamera ? ApolloColors.mocha : context.apolloColors;
    final style = switch (tone) {
      ApolloStatusDiscTone.accent => (
        background: colors.accent,
        foreground: colors.accentInk,
        halo: colors.halo,
      ),
      ApolloStatusDiscTone.quiet => (
        background: colors.sunk,
        foreground: colors.ink2,
        halo: colors.sunk.withValues(alpha: 0.4),
      ),
      ApolloStatusDiscTone.alert => (
        background: colors.sunk,
        foreground: colors.alert,
        halo: colors.alert.withValues(alpha: 0.14),
      ),
    };

    return Container(
      width: 132,
      height: 132,
      decoration: BoxDecoration(
        color: style.background,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: style.halo, spreadRadius: 26)],
      ),
      child: Center(child: Icon(icon, size: 56, color: style.foreground)),
    );
  }
}

class DesktopGatewayCard extends StatelessWidget {
  const new({required this.gateway, this.status, super.key});

  final PairedGateway gateway;
  final ({String label, ApolloHermesDotStyle dotStyle, VoidCallback? onCheck})?
  status;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final label = ApolloTypography.message(colors);
    final value = label.copyWith(color: colors.ink2);
    Widget row(String name, Widget content) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(name, style: label),
          content,
        ],
      ),
    );

    return Material(
      color: status == null ? colors.sunk : colors.bg,
      borderRadius: const BorderRadius.all(Radius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (status case final status?) ...[
            ApolloInkWell(
              onTap: status.onCheck,
              child: row(
                'Status',
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ApolloHermesDot(style: status.dotStyle),
                    const SizedBox(width: 7),
                    Flexible(child: Text(status.label, style: value)),
                  ],
                ),
              ),
            ),
            const Divider(),
          ],
          row(
            'Gateway',
            SelectionArea(
              child: Text(
                gateway.formattedFingerprint,
                style: ApolloTypography.mono(colors),
              ),
            ),
          ),
          const Divider(),
          row(
            'Relay',
            SelectionArea(child: Text(gateway.relayHostLabel, style: value)),
          ),
          const Divider(),
          row('Encryption', Text('End to end', style: value)),
        ],
      ),
    );
  }
}

class ApolloInlineCodeChip extends StatelessWidget {
  const new(this.text, {this.onDarkCamera = false, super.key});

  final String text;
  final bool onDarkCamera;

  @override
  Widget build(BuildContext context) {
    final colors = onDarkCamera ? ApolloColors.mocha : context.apolloColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      child: Text(text, style: ApolloTypography.inlineCode(colors)),
    );
  }
}

class ApolloCommandHint extends StatelessWidget {
  const new({
    required this.prefix,
    required this.command,
    required this.suffix,
    this.onDarkCamera = false,
    super.key,
  });

  final String prefix;
  final String command;
  final String suffix;
  final bool onDarkCamera;

  @override
  Widget build(BuildContext context) {
    final colors = onDarkCamera ? ApolloColors.mocha : context.apolloColors;
    final hintStyle = ApolloTypography.body(colors)
        .copyWith(fontSize: 14, height: 21 / 14, color: colors.ink2);

    return Text.rich(
      TextSpan(
        style: hintStyle,
        children: [
          TextSpan(text: prefix),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: ApolloInlineCodeChip(command, onDarkCamera: onDarkCamera),
          ),
          TextSpan(text: suffix),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
