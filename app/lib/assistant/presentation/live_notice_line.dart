import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:material_ui/material_ui.dart';

class LiveNoticeLine extends StatelessWidget {
  const new({required this.notice, required this.onRemedy, super.key});

  final LiveNotice notice;
  final ValueChanged<LiveRemedy> onRemedy;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final (:icon, :title, :detail, :remedy) = notice;
    return Semantics(
      container: true,
      liveRegion: true,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            Icon(icon, size: 22, color: colors.ink2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: ApolloTypography.message(colors)
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (detail != null)
                    Text(
                      detail,
                      style: ApolloTypography.message(colors)
                          .copyWith(fontSize: 14, color: colors.ink2),
                    ),
                  if (remedy != null)
                    TextButton(
                      onPressed: () => onRemedy(remedy),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        alignment: AlignmentDirectional.centerStart,
                      ),
                      child: Text(
                        remedy.label,
                        style: ApolloTypography.segmentLabel(colors.accent),
                      ),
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
