import 'package:apollo/shared/value_equality.dart';

/// In logical pixels from the top left corner of a display.
typedef DisplayPoint = ({double x, double y});

/// In logical pixels from the top left corner of a display.
typedef DisplayArea = ({double left, double top, double right, double bottom});

/// A point on one display. Two displays can have different scales, so moving to
/// another one takes [DisplayLayout.translate].
typedef DisplayPlace = ({String display, DisplayPoint point});

/// [id] stays the same when the display is unplugged and comes back. [free] is
/// what the system's own bars leave.
///
/// [left] and [top] say where the display is among the others, in a unit that
/// all of them share. [scale] is how many of those make a logical pixel.
final class const Display({
  required final String id,
  required final double left,
  required final double top,
  required final double width,
  required final double height,
  required final DisplayArea free,
  final double scale = 1,
}) with ValueEquality {
  @override
  List<Object?> get fields => [id, left, top, width, height, free, scale];
}

/// The main display comes first. There is always one.
final class const DisplayLayout(final List<Display> displays)
    with ValueEquality {
  Display get main => displays.first;

  /// The display called [id], or the main one when it is gone.
  Display find(String id) =>
      displays.firstWhere((display) => display.id == id, orElse: () => main);

  /// The same spot, seen from the display that it lies on. Between displays, it
  /// stays as it is.
  DisplayPlace locate(DisplayPlace place) {
    for (final display in displays) {
      final seen = translate(place, to: display.id);
      if (seen.point case (:final x, :final y)
          when x >= 0 && x < display.width && y >= 0 && y < display.height) {
        return seen;
      }
    }
    return place;
  }

  /// The same spot, seen from another display. It can lie outside that one, as
  /// when a window flies over from its neighbour. Both must be in the layout.
  DisplayPlace translate(DisplayPlace place, {required String to}) {
    final source = find(place.display);
    final target = find(to);
    return (
      display: target.id,
      point: (
        x:
            (source.left + place.point.x * source.scale - target.left) /
            target.scale,
        y:
            (source.top + place.point.y * source.scale - target.top) /
            target.scale,
      ),
    );
  }

  @override
  List<Object?> get fields => [displays];
}

abstract interface class Displays() {
  /// Fails with an [Exception] for the moment in which there is no display.
  Future<DisplayLayout> layout();

  /// A display was added, removed or changed, or the system's bars did.
  Stream<DisplayLayout> get changes;

  Future<DisplayPlace> pointer();
}
