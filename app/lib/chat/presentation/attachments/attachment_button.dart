import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

const List<(AttachmentSource, String, IconData)> _sources = [
  (AttachmentSource.photos, 'Photos', Icons.photo_library_outlined),
  (AttachmentSource.files, 'Files', Icons.folder_open_rounded),
];
const _limits = 'Up to $maxAttachmentCount files · $attachmentSizeLimit total';

class AttachmentButton extends StatelessWidget {
  const new({required this.enabled, required this.onSelected, super.key});

  final bool enabled;
  final ValueChanged<AttachmentSource> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    Widget button(VoidCallback open) => IconButton(
      tooltip: 'Attach photos or files',
      onPressed: enabled ? open : null,
      icon: Icon(Icons.add_rounded, color: colors.ink2),
    );

    if (!isDesktop) {
      return button(() async {
        final source = await _chooseAttachmentSource(context);
        if (context.mounted && source != null) onSelected(source);
      });
    }
    return MenuAnchor(
      animated: true,
      alignmentOffset: const Offset(0, 12),
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomStart,
        backgroundColor: WidgetStatePropertyAll(colors.raise),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: colors.line2),
          ),
        ),
      ),
      builder: (context, controller, _) =>
          button(controller.isOpen ? controller.close : controller.open),
      menuChildren: [
        for (final (source, label, icon) in _sources)
          MenuItemButton(
            leadingIcon: Icon(icon, size: 20, color: colors.accent),
            onPressed: enabled ? () => onSelected(source) : null,
            child: Text(label, style: ApolloTypography.message(colors)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Text(
            _limits,
            style: ApolloTypography.caption(colors)
                .copyWith(color: colors.ink2),
          ),
        ),
      ],
    );
  }
}

Future<AttachmentSource?> _chooseAttachmentSource(BuildContext context) {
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
            for (final (source, label, icon) in _sources)
              ListTile(
                leading: Icon(icon, color: colors.accent),
                title: Text(label, style: ApolloTypography.barTitle(colors)),
                onTap: () => Navigator.pop(context, source),
              ),
            const SizedBox(height: 12),
            Text(
              _limits,
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.ink2),
            ),
          ],
        ),
      ),
    ),
  );
}
