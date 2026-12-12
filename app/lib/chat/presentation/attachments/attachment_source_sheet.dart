import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:material_ui/material_ui.dart';

Future<AttachmentSource?> chooseAttachmentSource(BuildContext context) {
  final colors = context.apolloColors;
  return showModalBottomSheet<AttachmentSource>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: colors.raise,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: colors.accent),
              title: Text('Photos', style: ApolloTypography.barTitle(colors)),
              onTap: () => Navigator.pop(context, AttachmentSource.photos),
            ),
            ListTile(
              leading: Icon(Icons.folder_open_rounded, color: colors.accent),
              title: Text('Files', style: ApolloTypography.barTitle(colors)),
              onTap: () => Navigator.pop(context, AttachmentSource.files),
            ),
            const SizedBox(height: 12),
            Text(
              'Up to $maxAttachmentCount files · $attachmentSizeLimit total',
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.ink2),
            ),
          ],
        ),
      ),
    ),
  );
}
