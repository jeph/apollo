import 'dart:async';
import 'dart:ui';

import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter_test/flutter_test.dart';

final class FakeComputer implements ComputerStateSource {
  ComputerState current = (
    savesPower: false,
    reducesMotion: false,
    isLocked: false,
    isScreenOff: false,
  );
  final _changes = StreamController<ComputerState>.broadcast(sync: true);

  @override
  Stream<ComputerState> get changes => _changes.stream;

  @override
  Future<ComputerState> state() async => current;

  void change(ComputerState state) => _changes.add(current = state);
}

final class FakeDisplays implements Displays {
  DisplayLayout current = const DisplayLayout([
    Display(
      id: 'laptop',
      left: 0,
      top: 0,
      width: 1500,
      height: 1000,
      free: (left: 0, top: 40, right: 1500, bottom: 920),
    ),
    Display(
      id: 'monitor',
      left: 1500,
      top: 0,
      width: 2500,
      height: 1400,
      free: (left: 0, top: 30, right: 2500, bottom: 1400),
    ),
  ]);
  final _changes = StreamController<DisplayLayout>.broadcast(sync: true);
  Exception? failure;
  DisplayPlace mouse = (display: 'laptop', point: (x: 5, y: 5));

  @override
  Stream<DisplayLayout> get changes => _changes.stream;

  @override
  Future<DisplayLayout> layout() async {
    if (failure case final failure?) throw failure;
    return current;
  }

  void change(DisplayLayout layout) => _changes.add(current = layout);

  @override
  Future<DisplayPlace> pointer() async => mouse;
}

final class FakeFloatingWindows implements FloatingWindows {
  final List<FakeFloatingWindow> opened = [];
  FloatingWindowFailure? failure;
  Completer<void>? opening;

  /// Keeps whoever shows a window waiting.
  Future<void>? showing;

  @override
  Future<FloatingWindow> open(FloatingWindowSetup setup) async {
    await opening?.future;
    if (failure case final failure?) throw failure;
    final window = FakeFloatingWindow(setup)..showing = showing;
    opened.add(window);
    return window;
  }
}

final class FakeFloatingWindow(final FloatingWindowSetup setup)
    implements FloatingWindow {
  final _outsideClicks = StreamController<void>.broadcast(sync: true);
  final _fileDrags = StreamController<FileDrag>.broadcast(sync: true);
  late List<ClickableArea> clickable = setup.clickable;
  late DisplayPlace center = setup.center;
  bool isShown = false;
  bool isClosed = false;
  bool hasDialog = false;
  int focusRequests = 0;
  int feedbacks = 0;
  Future<void>? showing;

  void drag(FileDrag drag) => _fileDrags.add(drag);

  void clickOutside() => _outsideClicks.add(null);

  @override
  Stream<bool> get focusChanges => const Stream.empty();

  @override
  Stream<void> get outsideClicks => _outsideClicks.stream;

  @override
  Stream<FileDrag> get fileDrags => _fileDrags.stream;

  @override
  void moveTo(DisplayPlace center) => this.center = center;

  @override
  Future<void> setClickable(List<ClickableArea> areas) async =>
      clickable = areas;

  @override
  Future<void> giveFeedback() async => feedbacks++;

  @override
  Future<void> setHiddenFromPictures({required bool hidden}) async {}

  @override
  Future<void> show() async {
    isShown = true;
    await showing;
  }

  @override
  Future<void> hide() async => isShown = false;

  @override
  Future<void> takeFocus() async {
    isShown = true;
    focusRequests++;
  }

  @override
  Future<void> setHasDialog({required bool hasDialog}) async =>
      this.hasDialog = hasDialog;

  @override
  Future<void> close() async {
    isClosed = true;
    await _outsideClicks.close();
  }
}

/// A window next to the one of the test.
final class OtherWindowView(FlutterView view, @override final int viewId)
    extends TestFlutterView {
  this
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher as TestPlatformDispatcher,
        display: view.display as TestDisplay,
      );
}
