import 'dart:math' as math;

import 'package:apollo/desktop/domain/display.dart';

/// Where the sheet's window is on a desktop. The sheet keeps `insets` away from
/// its edges, in logical pixels.
typedef SheetPlace = ({
  double width,
  double height,
  DisplayPlace center,
  ({double side, double top, double bottom}) insets,
});

const _sheetWidth = 640.0;
const _maxSheetHeight = 900.0;

/// The sheet keeps this distance from the edges of its view by itself.
const sheetMargin = 8.0;

/// For the shadow around the sheet.
const _room = 40.0;

/// Near the bottom of the [display], in the middle of what the system's bars
/// leave. The window reaches behind the bars, so that the sheet slides in from
/// the edge of the display.
SheetPlace placeSheet(Display display) {
  final free = display.free;
  final width = math.min<double>(
    _sheetWidth + 2 * _room,
    free.right - free.left,
  );
  final below = display.height - free.bottom;
  final height = math.min<double>(
    _room + _maxSheetHeight + sheetMargin + below,
    display.height - free.top,
  );
  return (
    width: width,
    height: height,
    center: (
      display: display.id,
      point: (x: (free.left + free.right) / 2, y: display.height - height / 2),
    ),
    insets: (
      side: _room - sheetMargin,
      top: _room - sheetMargin,
      bottom: below,
    ),
  );
}
