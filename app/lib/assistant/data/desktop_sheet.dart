import 'dart:async';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/sheet_place.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter/foundation.dart';

/// The sheet slides out for 200 ms. Nothing may keep its window for long.
const _longestSlide = Duration(seconds: 1);

/// Opens and closes the window that has the assistant's sheet.
final class DesktopSheet({
  required final FloatingWindows _windows,
  required final Displays _displays,
}) {
  this {
    _displays.changes.listen(_follow);
  }

  final _events = StreamController<AssistantEvent>.broadcast(sync: true);
  final _fileDrags = StreamController<FileDrag>.broadcast(sync: true);
  final _place = ValueNotifier<SheetPlace?>(null);
  Future<FloatingWindow>? _window;
  ClickableBox? _area;
  Future<void> _closing = Future.value();
  bool _hasOpened = false;
  bool _isShown = false;
  Completer<void>? _leaving;
  int _holds = 0;

  Stream<AssistantEvent> get events => _events.stream;

  /// Files that are dragged over the sheet.
  Stream<FileDrag> get fileDrags => _fileDrags.stream;

  /// Pip sets off from the sheet, which slides out when he is on his way.
  Future<void> Function() sendPipOff = () async {};

  /// The window is gone, or it never opened. Another one may open already.
  void Function() onGone = () {};

  /// Whether it is there or about to be, until it starts to close.
  bool get isOpen => _window != null;

  /// Decides what the sheet opens with.
  Future<AssistantOpened> Function({required bool resume}) prepare = ({
    required resume,
  }) async => AssistantOpened(resume: resume);

  /// Where the window is, or was before it closed.
  ValueListenable<SheetPlace?> get place => _place;

  /// Whether a call is on, which the shortcut ends while the sheet is open.
  bool Function() isInCall = () => false;

  /// What the shortcut does.
  Future<void> toggle() async {
    if (_window == null) return await open(resume: false);
    if (!_hasOpened || !isInCall()) return await close();
    _events.add(const AssistantOpened(resume: false));
  }

  /// The sheet has slid out, so the window can go.
  void left() {
    if (_leaving case final leaving? when !leaving.isCompleted) {
      leaving.complete();
    }
  }

  /// Clicks beside [area] go to the app behind the sheet.
  void showAt(ClickableBox area) {
    if (area == _area) return;
    _area = area;
    unawaited(
      _window
          ?.then((window) => window.setClickable([area]))
          .onError<FloatingWindowFailure>((_, _) {}),
    );
  }

  Future<void> open({required bool resume}) async {
    if (_window case final window?) return await (await window).takeFocus();
    final opening = _window = _openWindow();
    try {
      final window = await opening;
      final event = await prepare(resume: resume);
      if (_window != opening) return;
      // Without a paired computer, this closes the sheet again at once.
      _hasOpened = true;
      _events.add(event);
      if (_window != opening) return;
      window.outsideClicks.listen((_) {
        if (_holds == 0) unawaited(close());
      });
      window.fileDrags.listen(_fileDrags.add);
      _isShown = true;
      await window.takeFocus();
    } on Exception {
      if (_window == opening) unawaited(close());
      throw AssistantFailure.failed;
    }
  }

  /// A window can't change its size, so it can't follow either.
  void _follow(DisplayLayout layout) {
    final place = _place.value;
    if (_window == null || place == null) return;
    final now = placeSheet(layout.find(place.center.display));
    if (now != place) unawaited(close());
  }

  Future<FloatingWindow> _openWindow() async {
    await _closing;
    final pointer = await _displays.pointer();
    final layout = await _displays.layout();
    final place = placeSheet(layout.find(pointer.display));
    _place.value = place;
    return await _windows.open((
      window: AppWindow.sheet,
      width: place.width,
      height: place.height,
      center: place.center,
      clickable: const [],
      mayTakeFocus: true,
      reportsOutsideClicks: true,
      hiddenFromPictures: false,
    ));
  }

  /// A click in a question of the system doesn't close the sheet.
  Future<T> keepDuring<T>(Future<T> Function() question) async {
    _holds++;
    try {
      return await question();
    } finally {
      _holds--;
    }
  }

  /// Until it opens again, pictures and videos of the screen leave it out.
  Future<void> hideFromPictures() async {
    try {
      await (await _window)?.setHiddenFromPictures(hidden: true);
    } on FloatingWindowFailure {
      // The window closed meanwhile.
    }
  }

  /// Like [keepDuring], for a dialog to choose files. Every start needs its
  /// end.
  Future<void> setHasDialog({required bool hasDialog}) async {
    _holds += hasDialog ? 1 : -1;
    try {
      await (await _window)?.setHasDialog(hasDialog: hasDialog);
    } on FloatingWindowFailure {
      // The window closed meanwhile.
    }
  }

  Future<void> close() => _close(takesPip: false);

  Future<void> _close({required bool takesPip}) async {
    final window = _window;
    if (window == null) return;
    final (hasOpened, isShown) = (_hasOpened, _isShown);
    _window = null;
    _area = null;
    _hasOpened = false;
    _isShown = false;
    await (_closing = _closeWindow(
      window,
      tells: hasOpened,
      slides: isShown,
      takesPip: takesPip,
    ));
  }

  Future<void> _closeWindow(
    Future<FloatingWindow> opening, {
    required bool tells,
    required bool slides,
    required bool takesPip,
  }) async {
    try {
      final window = await opening;
      final leaving = _leaving = Completer<void>();
      if (tells && !takesPip) {
        await sendPipOff().timeout(_longestSlide, onTimeout: () {});
      }
      if (tells) _events.add(const AssistantClosed());
      if (slides) {
        await leaving.future.timeout(_longestSlide, onTimeout: () {});
      }
      await window.hide();
      await window.close();
    } on Exception {
      // It never opened, or it is gone already.
    }
    if (takesPip) _events.add(const AssistantDismissed());
    onGone();
  }

  /// Something happened at Pip, whom the assistant follows like the sheet.
  void tell(AssistantEvent event) => _events.add(event);

  /// Closes the sheet and takes Pip away with it.
  Future<void> dismiss() async {
    if (isOpen) return await _close(takesPip: true);
    _events.add(const AssistantDismissed());
  }
}
