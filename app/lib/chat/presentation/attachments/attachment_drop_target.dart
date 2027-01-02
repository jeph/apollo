import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

typedef AttachmentLoader = Future<List<OutgoingAttachment>> Function(
  List<OutgoingAttachment> existing,
);

class const AttachmentDropTarget({
  required final bool Function() canDrop,
  required final ValueChanged<AttachmentLoader> onDrop,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<AttachmentDropTarget> createState() => _AttachmentDropTargetState();
}

class _AttachmentDropTargetState() extends State<AttachmentDropTarget> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final current = ModalRoute.isCurrentOf(context) != false;
    void drop(List<DropItem> files) {
      if (!current || !widget.canDrop() || files.isEmpty) return;
      widget.onDrop((existing) => _readDrop(files, existing));
    }

    void hover({required bool hovers}) {
      if (hovers && !(current && widget.canDrop())) return;
      setState(() => _hovering = hovers);
    }

    final drags = context.getInheritedWidgetOfExactType<FileDragScope>()?.drags;
    return _FileDragTarget(
      drags: drags,
      onHover: hover,
      onDrop: drop,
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

/// Tells everything in a floating window about the files that are dragged over
/// it. Only Apollo's own window hears of them from [DropTarget].
class const FileDragScope({
  required final Stream<FileDrag> drags,
  required super.child,
  super.key,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(FileDragScope oldWidget) => false;
}

class const _FileDragTarget({
  required final Stream<FileDrag>? drags,
  required final void Function({required bool hovers}) onHover,
  required final ValueChanged<List<DropItem>> onDrop,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_FileDragTarget> createState() => _FileDragTargetState();
}

class _FileDragTargetState() extends State<_FileDragTarget> {
  late final StreamSubscription<FileDrag>? _drags;
  bool _isHere = false;

  @override
  void initState() {
    super.initState();
    _drags = widget.drags?.listen(_follow);
  }

  void _follow(FileDrag drag) {
    switch (drag) {
      case FileDragMoved(:final point):
        _hover(_contains(point));
      case FileDragLeft():
        _hover(false);
      case FilesDropped(:final point, :final files):
        _hover(false);
        if (!_contains(point)) return;
        widget.onDrop([
          for (final (:path, :isFolder) in files)
            if (isFolder)
              DropItemDirectory(path, const [])
            else
              DropItemFile(path),
        ]);
    }
  }

  void _hover(bool isHere) {
    if (isHere == _isHere) return;
    _isHere = isHere;
    widget.onHover(hovers: isHere);
  }

  bool _contains(({double x, double y}) point) {
    final box = context.findRenderObject()! as RenderBox;
    return box.size.contains(box.globalToLocal(Offset(point.x, point.y)));
  }

  @override
  void dispose() {
    unawaited(_drags?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.drags != null
      ? widget.child
      : DropTarget(
          onDragEntered: (_) => widget.onHover(hovers: true),
          onDragExited: (_) => widget.onHover(hovers: false),
          onDragDone: (details) => widget.onDrop(details.files),
          child: widget.child,
        );
}

Future<List<OutgoingAttachment>> _readDrop(
  List<DropItem> files,
  List<OutgoingAttachment> existing,
) async {
  final access = <Uint8List>[];
  final drop = DesktopDrop.instance;
  Future<int> length(DropItem file) async {
    if (file is DropItemDirectory) {
      throw const AttachmentSelectionException(foldersNotAttachable);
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
