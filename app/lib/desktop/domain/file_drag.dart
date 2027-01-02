/// Files that the user drags over one of Apollo's windows. Points are in
/// logical pixels from its top left corner.
sealed class const FileDrag();

final class const FileDragMoved(final ({double x, double y}) point)
    extends FileDrag;

final class const FileDragLeft() extends FileDrag;

final class const FilesDropped(
  final ({double x, double y}) point,
  final List<({String path, bool isFolder})> files,
) extends FileDrag;
