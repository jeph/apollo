import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:material_ui/material_ui.dart';

class ChatConnectionBanner extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.now,
    this.onRetry,
    super.key,
  });

  final ChatConnectionSnapshot snapshot;
  final DateTime? now;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (!snapshot.isUnreachable &&
        snapshot.state != ChatGatewayConnectionState.connecting) {
      return const SizedBox.shrink();
    }
    return _ConnectionNotice(snapshot: snapshot, now: now, onRetry: onRetry);
  }
}

class _ConnectionNotice extends StatefulWidget {
  const new({required this.snapshot, required this.now, required this.onRetry});

  final ChatConnectionSnapshot snapshot;
  final DateTime? now;
  final VoidCallback? onRetry;

  @override
  State<_ConnectionNotice> createState() => _ConnectionNoticeState();
}

class _ConnectionNoticeState extends State<_ConnectionNotice> {
  static const _warningDelay = Duration(seconds: 5);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final since = widget.snapshot.disconnectedSince;
    final elapsed = since == null
        ? Duration.zero
        : widget.now?.difference(since);
    final remaining = _warningDelay - (elapsed ?? Duration.zero);
    if (remaining > Duration.zero) {
      _timer = Timer(remaining, () => setState(() => _timer = null));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final connecting = _timer != null;
    final tint = connecting ? colors.accent : colors.alert;
    final snapshot = widget.snapshot;
    final label = ApolloTypography.sectionLabel(colors)
        .copyWith(color: connecting ? colors.ink : colors.alert);
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: Color.alphaBlend(tint.withValues(alpha: 0.1), colors.bg),
          borderRadius: ApolloRadii.segmentBorder,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (connecting)
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: tint),
              )
            else
              Icon(Icons.cloud_off_rounded, color: tint, size: 18),
            const SizedBox(width: 8),
            if (connecting)
              Flexible(child: Text('Connecting…', style: label))
            else
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      snapshot.isRelayUnreachable
                          ? "Can't reach the relay"
                          : 'Hermes is out of reach',
                      style: label,
                    ),
                    if (widget.onRetry case final retry?)
                      ApolloInkWell(
                        onTap: retry,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Text(
                            'Try again',
                            style: label.copyWith(color: colors.ink),
                          ),
                        ),
                      )
                    else if (snapshot.disconnectedSince case final since?)
                      Text(
                        'Since ${formatClockTime(since.toLocal())}',
                        style: ApolloTypography.barSubtitle(colors)
                            .copyWith(color: colors.ink2),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
