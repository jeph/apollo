import 'dart:async';

import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter/services.dart';

final class MacFloatingWindows(final MethodChannel _channel)
    implements FloatingWindows {
  this {
    _channel.setMethodCallHandler(_receive);
  }

  final _open = <AppWindow, _MacFloatingWindow>{};

  @override
  Future<FloatingWindow> open(FloatingWindowSetup setup) async {
    final window = _MacFloatingWindow(setup.window, this);
    await _invoke(setup.window, 'open', {
      'order': setup.window.index,
      'width': setup.width,
      'height': setup.height,
      'center': _encodePlace(setup.center),
      'clickable': setup.clickable.map(_encodeArea).toList(),
      'mayTakeFocus': setup.mayTakeFocus,
      'reportsOutsideClicks': setup.reportsOutsideClicks,
      'hiddenFromPictures': setup.hiddenFromPictures,
    });
    return _open[setup.window] = window;
  }

  Future<void> _close(_MacFloatingWindow window) async {
    _open.remove(window._window);
    await _invoke(window._window, 'close');
    await window._focus.close();
    await window._outsideClicks.close();
    await window._fileDrags.close();
  }

  Future<void> _receive(MethodCall call) async {
    switch ((call.method, call.arguments)) {
      case (
        'focus',
        {'window': final String name, 'focused': final bool focused},
      ):
        _named(name)?._focus.add(focused);
      case ('outsideClick', {'window': final String name}):
        _named(name)?._outsideClicks.add(null);
      case ('fileDrag', {'window': final String name}):
        _named(name)?._fileDrags.add(_decodeDrag(call.arguments));
    }
  }

  _MacFloatingWindow? _named(String name) =>
      _open[AppWindow.values.asNameMap()[name]];

  Future<void> _invoke(
    AppWindow window,
    String method, [
    Map<String, Object> arguments = const {},
  ]) async {
    try {
      await _channel.invokeMethod<void>(method, {
        'window': window.name,
        ...arguments,
      });
    } on PlatformException catch (error) {
      throw FloatingWindowFailure.values.asNameMap()[error.code] ??
          FloatingWindowFailure.failed;
    }
  }
}

final class _MacFloatingWindow(
  final AppWindow _window,
  final MacFloatingWindows _windows,
) implements FloatingWindow {
  final _focus = StreamController<bool>.broadcast(sync: true);

  final _outsideClicks = StreamController<void>.broadcast(sync: true);

  final _fileDrags = StreamController<FileDrag>.broadcast(sync: true);

  @override
  Stream<bool> get focusChanges => _focus.stream;

  @override
  Stream<void> get outsideClicks => _outsideClicks.stream;

  @override
  Stream<FileDrag> get fileDrags => _fileDrags.stream;

  @override
  void moveTo(DisplayPlace center) => unawaited(
    _windows
        ._invoke(_window, 'moveTo', {'center': _encodePlace(center)})
        .onError<FloatingWindowFailure>((_, _) {}),
  );

  @override
  Future<void> setClickable(List<ClickableArea> areas) => _windows._invoke(
    _window,
    'setClickable',
    {'clickable': areas.map(_encodeArea).toList()},
  );

  @override
  Future<void> giveFeedback() => _windows._invoke(_window, 'giveFeedback');

  @override
  Future<void> setHiddenFromPictures({required bool hidden}) =>
      _windows._invoke(_window, 'setHiddenFromPictures', {'hidden': hidden});

  @override
  Future<void> show() => _windows._invoke(_window, 'show');

  @override
  Future<void> hide() => _windows._invoke(_window, 'hide');

  @override
  Future<void> takeFocus() => _windows._invoke(_window, 'takeFocus');

  @override
  Future<void> setHasDialog({required bool hasDialog}) =>
      _windows._invoke(_window, 'setHasDialog', {'hasDialog': hasDialog});

  @override
  Future<void> close() => _windows._close(this);
}

FileDrag _decodeDrag(Object? drag) => switch (drag) {
  {
    'x': final double x,
    'y': final double y,
    'files': final List<Object?> files,
  } =>
    FilesDropped(
      (x: x, y: y),
      [
        for (final file in files)
          if (file case {
            'path': final String path,
            'folder': final bool folder,
          })
            (path: path, isFolder: folder),
      ],
    ),
  {'x': final double x, 'y': final double y} => FileDragMoved((x: x, y: y)),
  _ => const FileDragLeft(),
};

Map<String, Object> _encodePlace(DisplayPlace place) => {
  'display': place.display,
  'x': place.point.x,
  'y': place.point.y,
};

Map<String, double> _encodeArea(ClickableArea area) => switch (area) {
  ClickableCircle(:final centerX, :final centerY, :final radius) => {
    'left': centerX - radius,
    'top': centerY - radius,
    'width': 2 * radius,
    'height': 2 * radius,
    'cornerRadius': radius,
  },
  ClickableBox(
    :final left,
    :final top,
    :final width,
    :final height,
    :final cornerRadius,
  ) =>
    {
      'left': left,
      'top': top,
      'width': width,
      'height': height,
      'cornerRadius': cornerRadius,
    },
};
