import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/window_cover.dart';
import 'package:material_ui/material_ui.dart';

const List<(AttachmentSource, String, IconData)> _sources = [
  (AttachmentSource.photos, 'Photos', Icons.photo_library_outlined),
  (AttachmentSource.files, 'Files', Icons.folder_open_rounded),
];
const (AttachmentSource, String, IconData) _screenshot = (
  AttachmentSource.screenshot,
  'Screenshot',
  Icons.screenshot,
);
const List<(AttachmentSource, String, IconData)> _mobileSources = [
  (AttachmentSource.camera, 'Take photo', Icons.photo_camera_outlined),
  ..._sources,
];

class const AttachmentButton({
  required final bool enabled,
  required final bool allowScreenshot,
  required final ValueChanged<AttachmentSource> onSelected,
  super.key,
}) extends StatelessWidget {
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
    return _DesktopMenu(
      button: button,
      entries: [..._sources, if (allowScreenshot) _screenshot],
      onSelected: enabled ? onSelected : null,
    );
  }
}

class const _DesktopMenu({
  required final Widget Function(VoidCallback open) button,
  required final List<(AttachmentSource, String, IconData)> entries,
  required final ValueChanged<AttachmentSource>? onSelected,
}) extends StatefulWidget {
  @override
  State<_DesktopMenu> createState() => _DesktopMenuState();
}

class _DesktopMenuState() extends State<_DesktopMenu> {
  WindowCover? _cover;

  @override
  void initState() {
    super.initState();
    _cover = WindowCoverScope.of(context);
  }

  @override
  void dispose() {
    _cover?.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final onSelected = widget.onSelected;
    return MenuAnchor(
      onOpen: () => _cover?.add(this),
      onClose: () => _cover?.remove(this),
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
          widget.button(controller.isOpen ? controller.close : controller.open),
      menuChildren: [
        for (final (source, label, icon) in widget.entries)
          MenuItemButton(
            leadingIcon: Icon(icon, size: 20, color: colors.accent),
            onPressed: onSelected == null ? null : () => onSelected(source),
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
              if (allowScreenshot) _screenshot,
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
