import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:material_ui/material_ui.dart';

final class InAppBanner extends StatelessWidget {
  const new({
    required this.title,
    required this.body,
    required this.kind,
    required this.onTap,
    super.key,
  });

  final String title;
  final String body;
  final NoticeKind kind;
  final VoidCallback onTap;

  IconData get _icon => switch (kind) {
    NoticeKind.reply => Icons.check_circle_outline_rounded,
    NoticeKind.question => activityStepIconDataForKind(
      ActivityStepIconKind.question,
    ),
    NoticeKind.approval => activityStepIconDataForKind(
      ActivityStepIconKind.terminal,
    ),
    NoticeKind.inbox => Icons.inbox_outlined,
    NoticeKind.failure => Icons.error_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Semantics(
      container: true,
      liveRegion: true,
      button: true,
      child: Material(
        color: colors.raise,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(34),
          side: BorderSide(color: colors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: ApolloInkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 18, 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.wash,
                  ),
                  child: Icon(
                    _icon,
                    size: 22,
                    color: kind == NoticeKind.failure
                        ? colors.alert
                        : colors.accent,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(child: LayoutBuilder(builder: _buildContent)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, BoxConstraints constraints) {
    final colors = context.apolloColors;
    final stacked =
        constraints.maxWidth < MediaQuery.textScalerOf(context).scale(15) * 13;
    final needsReview =
        kind == NoticeKind.question || kind == NoticeKind.approval;
    final review = needsReview
        ? Text(
            'Review',
            style: ApolloTypography.barTitle(colors)
                .copyWith(color: colors.accent, fontSize: 14.5),
          )
        : null;
    final message = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ApolloTypography.barTitle(colors)
              .copyWith(fontSize: 15, height: 20 / 15),
        ),
        Text(
          body,
          maxLines: stacked ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: ApolloTypography.rowValue(colors).copyWith(height: 20 / 15),
        ),
        if (stacked && review != null) review,
      ],
    );
    if (stacked || review == null) return message;
    return Row(
      children: [
        Expanded(child: message),
        const SizedBox(width: 13),
        review,
      ],
    );
  }
}
