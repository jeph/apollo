import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:material_ui/material_ui.dart';

class ChatConnectionOverlay extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.now,
    required this.child,
    super.key,
  });

  final ChatConnectionSnapshot snapshot;
  final DateTime? now;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: Center(
            child: ChatConnectionBanner(snapshot: snapshot, now: now),
          ),
        ),
      ),
    ],
  );
}

class ChatConnectionBanner extends StatelessWidget {
  const new({required this.snapshot, required this.now, super.key});

  final ChatConnectionSnapshot snapshot;
  final DateTime? now;

  @override
  Widget build(BuildContext context) => snapshot.isInterrupted
      ? _ConnectionNotice(snapshot: snapshot, now: now)
      : const SizedBox.shrink();
}

class _ConnectionNotice extends StatefulWidget {
  const new({required this.snapshot, required this.now});

  final ChatConnectionSnapshot snapshot;
  final DateTime? now;

  @override
  State<_ConnectionNotice> createState() => _ConnectionNoticeState();
}

class _ConnectionNoticeState extends State<_ConnectionNotice> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final since = widget.snapshot.disconnectedSince;
    final elapsed = since == null
        ? Duration.zero
        : widget.now?.difference(since);
    final remaining =
        ChatConnectionLabel.warningDelay - (elapsed ?? Duration.zero);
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
  Widget build(BuildContext context) => ChatConnectionLabel(
    snapshot: widget.snapshot,
    connecting: _timer != null,
    floating: true,
  );
}

/// What is wrong with the connection, or that Apollo is still [connecting].
class ChatConnectionLabel extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.connecting,
    required this.floating,
    this.onRetry,
    super.key,
  });

  /// How long connecting may take before it counts as a problem.
  static const warningDelay = Duration(seconds: 5);

  final ChatConnectionSnapshot snapshot;
  final bool connecting;
  final bool floating;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final tint = connecting ? colors.accent : colors.alert;
    final label = ApolloTypography.sectionLabel(colors)
        .copyWith(color: connecting ? colors.ink : colors.alert);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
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
          Flexible(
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
                if (onRetry case final retry?)
                  Semantics(
                    container: true,
                    button: true,
                    child: ApolloInkWell(
                      onTap: retry,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: floating ? 4 : 10,
                        ),
                        child: Text(
                          'Try again',
                          style: label.copyWith(color: colors.ink),
                        ),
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
    );
    return Semantics(
      liveRegion: true,
      child: floating
          ? Container(
              margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: Color.alphaBlend(tint.withValues(alpha: 0.1), colors.bg),
                borderRadius: ApolloRadii.segmentBorder,
                border: Border.all(color: colors.line2),
                boxShadow: kElevationToShadow[3],
              ),
              child: Material(type: MaterialType.transparency, child: content),
            )
          : content,
    );
  }
}
