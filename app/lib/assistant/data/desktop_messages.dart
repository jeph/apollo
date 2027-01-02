import 'dart:async';

import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter/foundation.dart';

/// As long as Android's long toast.
const _shownFor = Duration(milliseconds: 3500);

const _width = 480.0;
const _height = 96.0;
const _fromBottom = 24.0;

/// Short texts over whatever is open, near the bottom of the display with the
/// pointer. They go by themselves and leave clicks and keys to the app below.
final class DesktopMessages({
  required final FloatingWindows _windows,
  required final Displays _displays,

  /// Has a screen reader say it.
  required final void Function(String text) _announce,
}) {
  final _text = ValueNotifier<String>('');
  FloatingWindow? _window;
  Timer? _leaving;
  Future<void>? _closing;
  Future<void> _work = Future.value();

  ValueListenable<String> get text => _text;

  /// Replaces the last one. Fails with an [Exception] when it can't be shown.
  Future<void> show(String text) {
    final shown = _work.then((_) => _show(text));
    _work = shown.onError<Exception>((_, _) {});
    return shown;
  }

  Future<void> _show(String text) async {
    await _closing;
    await _close(_window);
    final display = (await _displays.pointer()).display;
    final free = (await _displays.layout()).find(display).free;
    _text.value = text;
    final window = _window = await _windows.open((
      window: AppWindow.message,
      width: _width,
      height: _height,
      center: (
        display: display,
        point: (
          x: (free.left + free.right) / 2,
          y: free.bottom - _fromBottom - _height / 2,
        ),
      ),
      clickable: const [],
      mayTakeFocus: false,
      reportsOutsideClicks: false,
      hiddenFromPictures: true,
    ));
    _leaving = Timer(_shownFor, () => _closing = _close(window));
    await window.show();
    _announce(text);
  }

  Future<void> _close(FloatingWindow? window) async {
    if (window == null || window != _window) return;
    _leaving?.cancel();
    _window = null;
    try {
      await window.hide();
      await window.close();
    } on FloatingWindowFailure {
      // It is gone already.
    }
  }
}
