import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

typedef AttachmentLoader = Future<List<OutgoingAttachment>> Function(
  List<OutgoingAttachment> existing,
);

class AttachmentDropTarget extends StatefulWidget {
  const new({
    required this.canDrop,
    required this.onDrop,
    required this.child,
    super.key,
  });

  final bool Function() canDrop;
  final ValueChanged<AttachmentLoader> onDrop;
  final Widget child;

  @override
  State<AttachmentDropTarget> createState() => _AttachmentDropTargetState();
}

class _AttachmentDropTargetState extends State<AttachmentDropTarget> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final current = ModalRoute.isCurrentOf(context) != false;
    return DropTarget(
      onDragEntered: (_) {
        if (current && widget.canDrop()) setState(() => _hovering = true);
      },
      onDragExited: (_) => setState(() => _hovering = false),
      onDragDone: (details) {
        if (!current || !widget.canDrop() || details.files.isEmpty) return;
        widget.onDrop((existing) => _readDrop(details.files, existing));
      },
      child: Stack(
        children: [
          widget.child,
          if (_hovering && current && widget.canDrop())
            Positioned.fill(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.wash,
                  shape: StadiumBorder(side: BorderSide(color: colors.accent)),
                ),
                child: Center(
                  child: Text(
                    'Drop files to attach',
                    style: ApolloTypography.message(colors)
                        .copyWith(color: colors.accent),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<List<OutgoingAttachment>> _readDrop(
  List<DropItem> files,
  List<OutgoingAttachment> existing,
) async {
  final access = <Uint8List>[];
  final drop = DesktopDrop.instance;
  Future<int> length(DropItem file) async {
    if (file is DropItemDirectory) {
      throw const AttachmentSelectionException('Folders cannot be attached.');
    }
    final bookmark = file.extraAppleBookmark;
    if (bookmark != null &&
        await drop.startAccessingSecurityScopedResource(bookmark: bookmark)) {
      access.add(bookmark);
    }
    return await file.length();
  }

  try {
    return await readAttachments(
      files.map(
        (file) => (
          name: file.name,
          length: () => length(file),
          readAsBytes: file.readAsBytes,
        ),
      ),
      existing,
      source: AttachmentSource.files,
    );
  } finally {
    for (final bookmark in access) {
      await drop.stopAccessingSecurityScopedResource(bookmark: bookmark);
    }
  }
}
