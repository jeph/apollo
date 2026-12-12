import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:material_ui/material_ui.dart';

class ChatConnectionBanner extends StatelessWidget {
  const new({required this.snapshot, super.key});

  final ChatConnectionSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final relayDown = snapshot.isRelayUnreachable;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.alert.withValues(alpha: 0.08),
            colors.bg,
          ),
          border: Border.all(color: colors.alert.withValues(alpha: 0.4)),
          borderRadius: ApolloRadii.segmentBorder,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_off_rounded, color: colors.alert, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          relayDown
                              ? "Can't reach the relay"
                              : 'Hermes is out of reach',
                          style: ApolloTypography.barTitle(colors),
                        ),
                        if (snapshot.disconnectedSince case final since?)
                          Text(
                            'Since ${formatClockTime(since.toLocal())}',
                            style: ApolloTypography.barSubtitle(colors)
                                .copyWith(color: colors.ink2),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      relayDown
                          ? 'Sending is paused until Apollo reconnects.'
                          : 'Messages will send when Hermes is back.',
                      style: ApolloTypography.caption(colors)
                          .copyWith(color: colors.ink),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
