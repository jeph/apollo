import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

const List<(AttachmentSource, String, IconData)> _sources = [
  (AttachmentSource.photos, 'Photos', Icons.photo_library_outlined),
  (AttachmentSource.files, 'Files', Icons.folder_open_rounded),
];
const List<(AttachmentSource, String, IconData)> _mobileSources = [
  (AttachmentSource.camera, 'Take photo', Icons.photo_camera_outlined),
  ..._sources,
];

class AttachmentButton extends StatelessWidget {
  const new({
    required this.enabled,
    required this.allowScreenshot,
    required this.onSelected,
    super.key,
  });

  final bool enabled;
  final bool allowScreenshot;
  final ValueChanged<AttachmentSource> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    Widget button(VoidCallback open) => IconButton(
      tooltip: 'Attach photos or files',
      onPressed: enabled ? open : null,
      color: colors.ink2,
      disabledColor: colors.ink3,
      icon: const Icon(Icons.add_rounded),
    );

    if (!isDesktop) {
      return button(() async {
        if (ModalRoute.of(context)?.isCurrent == false) return;
        if (allowScreenshot) FocusManager.instance.primaryFocus?.unfocus();
        final source = await _chooseAttachmentSource(
          context,
          allowScreenshot: allowScreenshot,
        );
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
      ],
    );
  }
}

Future<AttachmentSource?> _chooseAttachmentSource(
  BuildContext context, {
  required bool allowScreenshot,
}) {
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
            for (final (source, label, icon) in [
              ..._mobileSources,
              if (allowScreenshot)
                (AttachmentSource.screenshot, 'Screenshot', Icons.screenshot),
            ])
              ListTile(
                leading: Icon(icon, color: colors.accent),
                title: Text(label, style: ApolloTypography.barTitle(colors)),
                onTap: () {
                  if (ModalRoute.of(context)?.isCurrent == true) {
                    Navigator.pop(context, source);
                  }
                },
              ),
          ],
        ),
      ),
    ),
  );
}
