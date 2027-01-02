import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';

/// Covers a whole display, for Skydive to draw on. Every click goes through it.
final class InkWindow(final FloatingWindows _windows) {
  Future<FloatingWindow?> _latest = Future.value();

  /// Covers [display] and nothing else from now on. Throws a
  /// [FloatingWindowFailure].
  Future<void> cover(Display display) => _replace(() => _open(display));

  Future<void> close() => _replace(() async => null);

  Future<FloatingWindow> _open(Display display) async {
    final window = await _windows.open((
      window: AppWindow.ink,
      width: display.width,
      height: display.height,
      center: (
        display: display.id,
        point: (x: display.width / 2, y: display.height / 2),
      ),
      clickable: const [],
      mayTakeFocus: false,
      reportsOutsideClicks: false,
      // Skydive has to see its own ink.
      hiddenFromPictures: false,
    ));
    await window.show();
    return window;
  }

  /// One after another, because there can only be one.
  Future<void> _replace(Future<FloatingWindow?> Function() open) {
    final before = _latest;
    Future<FloatingWindow?> replace() async {
      await (await before)?.close();
      return await open();
    }

    final replacing = replace();
    _latest = replacing.onError<FloatingWindowFailure>((_, _) => null);
    return replacing;
  }
}
