import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

/// Where a window takes clicks, in logical pixels from its top left corner.
/// Everywhere else they reach the app below, however much is drawn there.
@immutable
sealed class const ClickableArea();

final class const ClickableCircle({
  required final double centerX,
  required final double centerY,
  required final double radius,
}) extends ClickableArea with ValueEquality {
  @override
  List<Object?> get fields => [centerX, centerY, radius];
}

final class const ClickableBox({
  required final double left,
  required final double top,
  required final double width,
  required final double height,
  final double cornerRadius = 0,
}) extends ClickableArea with ValueEquality {
  @override
  List<Object?> get fields => [left, top, width, height, cornerRadius];
}

/// The size can't change while the window is open, because the whole app would
/// wait for the next picture of it. Make it big enough for everything it shows.
typedef FloatingWindowSetup = ({
  AppWindow window,
  double width,
  double height,

  /// Where the middle of the window is.
  DisplayPlace center,
  List<ClickableArea> clickable,

  /// Without this, neither a click nor [FloatingWindow.takeFocus] gives the
  /// window the keyboard.
  bool mayTakeFocus,

  /// Whether [FloatingWindow.outsideClicks] tells anything.
  bool reportsOutsideClicks,
  bool hiddenFromPictures,
});

enum FloatingWindowFailure implements Exception {
  /// This version of Apollo can't open a second window.
  unavailable,
  failed,
}

/// Transparent and borderless, above other apps, the system's bars and apps in
/// full screen. It never brings Apollo's own window forward.
abstract interface class FloatingWindow() {
  /// True when the window gets the keyboard, and false when it loses it, as
  /// after a click in another app.
  Stream<bool> get focusChanges;

  /// The user clicked another app or Apollo's own window, but not another
  /// floating window. Dragging something out of there is no click, as it may be
  /// dropped here.
  Stream<void> get outsideClicks;

  /// Files over [ClickableArea]s. Only for a window that may take the focus,
  /// which it does when they are dropped.
  Stream<FileDrag> get fileDrags;

  /// Cheap enough for every frame. The window stays where it is when the
  /// display is gone, because [Displays.changes] is about to say so.
  void moveTo(DisplayPlace center);

  Future<void> setClickable(List<ClickableArea> areas);

  /// Lets the user feel something at the finger that is on the trackpad, if the
  /// computer has one that can.
  Future<void> giveFeedback();

  /// Whether pictures and videos of the screen leave the window out.
  Future<void> setHiddenFromPictures({required bool hidden});

  /// Shows the window again after [hide], without giving it the keyboard.
  Future<void> show();

  /// Gives the keyboard back to the app that had it.
  Future<void> hide();

  /// Shows the window and gives it the keyboard. The app in front stays there.
  Future<void> takeFocus();

  /// Call it around a dialog of the system that belongs to this window, such as
  /// one to choose files. The dialog then doesn't gray out the whole window.
  Future<void> setHasDialog({required bool hasDialog});

  Future<void> close();
}

abstract interface class FloatingWindows() {
  /// Opens a window that is hidden until [FloatingWindow.show], and already
  /// has its first picture then. It starts in the middle of the main display
  /// when its own is gone. Throws a [FloatingWindowFailure].
  Future<FloatingWindow> open(FloatingWindowSetup setup);
}
