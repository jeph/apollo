import 'dart:async';

import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/docked_pip.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:flutter/foundation.dart';

/// Brings Pip into the sheet and back. He flies in his own window, because the
/// sheet's doesn't reach the edge of the display. Once he is at his seat, the
/// sheet shows him, so that he moves with it.
final class PipHandover({
  required final DesktopSheet _sheet,
  required final DockedPip _docked,
  required final Pip _pip,

  /// Comes when he has something to wear, and can be drawn.
  required final Future<void> _dressed,

  /// How many physical pixels a logical one has in the sheet.
  required final double Function() _sheetPixelRatio,
}) implements BubbleHandover {
  /// macOS can show a frame of one window later than that of another. So both
  /// show him at the same place for this long, or he would flicker.
  static const _overlap = Duration(milliseconds: 50);

  final _shownIn = ValueNotifier<AppWindow?>(AppWindow.pip);
  final _leftIn = ValueNotifier<AppWindow?>(null);
  Timer? _leaving;
  bool _isSeen = true;
  bool _isInSheet = false;
  OrbPlace? _seat;

  /// The window that shows him, or null while nobody can see him, as on a
  /// screen that is off.
  ValueListenable<AppWindow?> get shownIn => _shownIn;

  /// The window that he just left, which still shows him.
  ValueListenable<AppWindow?> get leftIn => _leftIn;

  bool get isInSheet => _isInSheet;

  /// Whether anybody can see him, unlike on a screen that is off.
  void show({required bool isSeen}) {
    _isSeen = isSeen;
    _show();
  }

  /// Where he belongs in the sheet, which may change while it is open.
  void follow({required OrbPlace? seat}) {
    _seat = seat;
    _fitSeat();
  }

  void _fitSeat() {
    final seat = _seat;
    if (!_isInSheet || !_sheet.isOpen || seat == null) return;
    _pip.size = _inSheet(seat).size;
  }

  void _show() {
    final last = _shownIn.value;
    final now = switch ((_isSeen, _isInSheet)) {
      (false, _) => null,
      (true, true) => AppWindow.sheet,
      (true, false) => AppWindow.pip,
    };
    if (now == last) return;
    _leaving?.cancel();
    _leftIn.value = now == null ? null : last;
    _shownIn.value = now;
    if (_leftIn.value == null) return;
    _leaving = Timer(_overlap, () => _leftIn.value = null);
  }

  /// Without a flight, he is in the sheet from the start.
  @override
  Future<AssistantEntrance> enter() async {
    final place = _sheet.place.value;
    if (!_sheet.isOpen || place == null) throw AssistantFailure.failed;
    final from = _isInSheet
        ? null
        : _docked.away(display: place.center.display);
    if (from == null || !_docked.isAnimated) {
      unawaited(_dressed.then((_) => _settle()));
      return (bubble: null, from: null);
    }
    final ratio = _sheetPixelRatio();
    final corner = _corner;
    return (
      bubble: null,
      from: (
        centerX: (from.center.x - corner.x) * ratio,
        centerY: (from.center.y - corner.y) * ratio,
        diameter: from.size * Pip.diameter * ratio,
      ),
    );
  }

  @override
  Future<void> showFlight(OrbPlace place, {required bool isLanded}) async {
    // A sheet that closes may still tell about his old way in.
    if (!_sheet.isOpen || _isInSheet || !_docked.isAway) return;
    final (:center, :size) = _inSheet(place);
    _docked.moveTo(center, size: size);
    if (isLanded) _settle();
  }

  /// The sheet has a window of its own, which shows itself.
  @override
  Future<void> takeOver() async {}

  /// Never needed, because there is no [AssistantLeaving] here.
  @override
  Future<void> giveBack() async {}

  void _settle() {
    if (!_sheet.isOpen) return;
    _isInSheet = true;
    _docked.settleAway();
    _fitSeat();
    _show();
  }

  /// Before the sheet slides out. False when he isn't on his way home then.
  Future<bool> sendHome() async {
    if (!_isInSheet && !_docked.isAway) return false;
    if (_isInSheet) {
      final seat = _seat;
      if (seat == null || !await _docked.prepareReturn(_inSheet(seat).center)) {
        return false;
      }
      // The user may drag the sheet down meanwhile.
      final (:center, :size) = _inSheet(_seat ?? seat);
      _docked.moveTo(center, size: size);
      _isInSheet = false;
      _show();
      await Future<void>.delayed(_overlap);
    }
    _docked.flyHome();
    return true;
  }

  /// The sheet is gone, and he with it if he was still there. False when he is
  /// needed in the next one already.
  Future<bool> end() async {
    if (_isInSheet) await _docked.vanish();
    if (_sheet.isOpen) return false;
    _isInSheet = false;
    _show();
    return true;
  }

  DisplayPoint get _corner {
    final (:width, :height, :center, insets: _) = _sheet.place.value!;
    return (x: center.point.x - width / 2, y: center.point.y - height / 2);
  }

  ({DisplayPlace center, double size}) _inSheet(OrbPlace place) {
    final ratio = _sheetPixelRatio();
    final corner = _corner;
    return (
      center: (
        display: _sheet.place.value!.center.display,
        point: (
          x: corner.x + place.centerX / ratio,
          y: corner.y + place.centerY / ratio,
        ),
      ),
      size: place.diameter / ratio / Pip.diameter,
    );
  }
}
