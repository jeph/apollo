import 'dart:async';

import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';

/// The window that Pip is in. He is in its middle, and it has room for all he
/// does.
final class PipWindow({
  required final FloatingWindows _windows,
  required final Displays _displays,
  required final Pip _pip,
}) {
  this {
    _displays.changes.listen((layout) => _layout = layout);
  }

  static final _shape = ClickableCircle(
    centerX: Pip.reach,
    centerY: Pip.reach,
    radius: Pip.diameter / 2,
  );

  DisplayLayout? _layout;
  Future<FloatingWindow>? _opening;
  FloatingWindow? _window;
  late DisplayPlace _center;
  Future<void> _closing = Future.value();

  /// Null while he isn't shown.
  String? get display => _window == null ? null : _center.display;

  /// Shows him at [center], unless [close] comes first. Throws a
  /// [FloatingWindowFailure].
  Future<void> open(DisplayPlace center) async {
    if (_opening != null) return;
    final opening = _opening = _open(center);
    try {
      final window = await opening;
      if (_opening != opening) return;
      _window = window;
      await window.show();
    } on FloatingWindowFailure {
      if (_opening == opening) _opening = null;
      rethrow;
    }
  }

  Future<FloatingWindow> _open(DisplayPlace center) async {
    await _closing;
    _layout ??= await _displays.layout();
    _follow(center);
    return await _windows.open((
      window: AppWindow.pip,
      width: 2 * Pip.reach,
      height: 2 * Pip.reach,
      center: center,
      clickable: [_shape],
      mayTakeFocus: false,
      reportsOutsideClicks: false,
      hiddenFromPictures: false,
    ));
  }

  /// Cheap enough for every frame. He lags behind a little.
  void moveTo(DisplayPlace center) {
    _window?.moveTo(center);
    _follow(center);
  }

  /// Where he is, or was before the window closed.
  DisplayPlace get center => _center;

  /// Without a layout there is no window yet.
  void _follow(DisplayPlace center) {
    _center = center;
    final display = _layout?.find(center.display);
    if (display == null) return;
    _pip.spot = (
      x: display.left + center.point.x * display.scale,
      y: display.top + center.point.y * display.scale,
      scale: display.scale,
    );
  }

  void giveFeedback() => unawaited(_window?.giveFeedback());

  /// Another window shows him now, and this one waits for him without taking
  /// clicks.
  void leaveEmpty() {
    _pip.spot = null;
    _setClickable(const []);
  }

  void takeClicks() => _setClickable([_shape]);

  void _setClickable(List<ClickableArea> areas) => unawaited(
    _window?.setClickable(areas).onError<FloatingWindowFailure>((_, _) {}),
  );

  Future<void> close() {
    final opening = _opening;
    if (opening == null) return _closing;
    _opening = null;
    _window = null;
    return _closing = _close(opening);
  }

  Future<void> _close(Future<FloatingWindow> opening) async {
    try {
      final window = await opening;
      await window.hide();
      await window.close();
    } on FloatingWindowFailure {
      // It never opened.
    }
  }
}
