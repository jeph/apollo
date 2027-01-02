import 'dart:async';

import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter/foundation.dart';

/// `reveal` goes up to 1 as the X slides in. It has caught what is dragged once
/// `isCaptured`. Dropping it there can hang up, too.
typedef DropTargetLook = ({double reveal, bool isCaptured, bool hangsUp});

const DropTargetLook _gone = (reveal: 0, isCaptured: false, hangsUp: false);

/// The X that something can be dropped on. Its window opens with the first drag
/// and then only hides, so that it is there at once the next time.
final class DropTarget(final FloatingWindows _windows) {
  static const width = 360.0;

  /// From the middle of the X to both ends of its window. Below, that is as far
  /// as the shared rules keep it from the bottom.
  static const above = 40.0;
  static const below = 100.0;

  final _look = ValueNotifier<DropTargetLook>(_gone);
  Future<FloatingWindow>? _window;
  DisplayPlace? _place;

  ValueListenable<DropTargetLook> get look => _look;

  /// Shows the middle of the X at [place].
  void show(DisplayPlace place, DropTargetLook look) {
    _look.value = look;
    if (place == _place) return;
    _place = place;
    unawaited(_appear(place));
  }

  void hide() {
    if (_place == null) return;
    _place = null;
    _look.value = _gone;
    unawaited(_disappear());
  }

  Future<void> close() async {
    final window = _window;
    _window = null;
    hide();
    try {
      await (await window)?.close();
    } on FloatingWindowFailure {
      // It never opened.
    }
  }

  /// Without a window for the X, dragging still works.
  Future<void> _appear(DisplayPlace place) async {
    final center = (
      display: place.display,
      point: (x: place.point.x, y: place.point.y + (below - above) / 2),
    );
    try {
      final window = await (_window ??= _windows.open((
        window: AppWindow.dropTarget,
        width: width,
        height: above + below,
        center: center,
        clickable: const [],
        mayTakeFocus: false,
        reportsOutsideClicks: false,
        hiddenFromPictures: false,
      )));
      if (_place != place) return;
      window.moveTo(center);
      await window.show();
    } on FloatingWindowFailure {
      _window = null;
    }
  }

  Future<void> _disappear() async {
    try {
      final window = await _window;
      if (_place == null) await window?.hide();
    } on FloatingWindowFailure {
      // It never opened.
    }
  }
}
