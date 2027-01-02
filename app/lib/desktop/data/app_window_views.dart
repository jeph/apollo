import 'dart:ui';

import 'package:apollo/desktop/domain/app_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Follows the windows that the platform opens next to Apollo's own.
final class AppWindowViews(
  final MethodChannel _channel, {
  required final FlutterView? Function({required int id}) _find,
}) {
  final _open = ValueNotifier<Map<AppWindow, FlutterView>>(const {});
  final _values = Expando<TextEditingValue>();
  bool _hadMoreWindows = false;

  final Map<AppWindow, ValueNotifier<AppWindowState?>> _states = {
    for (final window in AppWindow.values)
      window: ValueNotifier<AppWindowState?>(null),
  };

  ValueListenable<Map<AppWindow, FlutterView>> get open => _open;

  /// Null until the platform reports the first ones.
  Map<AppWindow, ValueListenable<AppWindowState?>> get states => _states;

  void start() {
    _channel.setMethodCallHandler(_handle);
    final platform = SemanticsBinding.instance.platformDispatcher;
    final perform = platform.onSemanticsActionEvent;
    platform.onSemanticsActionEvent = (action) =>
        perform?.call(action.copyWith(viewId: _viewOf(action)));
  }

  Future<void> _handle(MethodCall call) async {
    final left = _field;
    if (left != null) _values[left] = left.textEditingValue;
    switch ((call.method, call.arguments)) {
      case ('open', {'window': final String window, 'view': final int id}):
        _hadMoreWindows = true;
        _open.value = {
          ..._open.value,
          AppWindow.values.byName(window): _find(id: id)!,
        };
        await _nextFrame();
      case ('close', final String window):
        _open.value = {..._open.value}..remove(AppWindow.values.byName(window));
        await _nextFrame();
      case ('states', final Map<Object?, Object?> states):
        _update(states);
        await Future<void>.value();
      default:
        throw MissingPluginException();
    }
    final entered = _field;
    if (entered != null && entered != left) _restoreSelection(entered);
  }

  EditableTextState? get _field => FocusManager.instance.primaryFocus?.context
      ?.findAncestorStateOfType<EditableTextState>();

  /// Flutter selects all of a single line that gets the focus, so the next key
  /// would replace what was typed before the window lost the keyboard.
  void _restoreSelection(EditableTextState field) {
    final left = _values[field];
    final value = field.textEditingValue;
    if (left == null || left.text != value.text) return;
    field.userUpdateTextEditingValue(
      value.copyWith(selection: left.selection),
      null,
    );
  }

  void _update(Map<Object?, Object?> states) {
    final focused = _focused;
    for (final MapEntry(key: window, value: state) in _states.entries) {
      state.value = switch (states[window.name]) {
        {'isVisible': final bool isVisible, 'hasFocus': final bool hasFocus} =>
          (isVisible: isVisible, hasFocus: hasFocus),
        _ => (isVisible: false, hasFocus: false),
      };
    }
    if (_focused case final window? when window != focused) _focus(window);
  }

  AppWindow? get _focused => AppWindow.values
      .where((window) => _states[window]!.value?.hasFocus ?? false)
      .firstOrNull;

  /// Without this, Flutter keeps typing into the window that had the keyboard
  /// before, also after that one is closed. Until there was another window,
  /// Apollo's own needs no help.
  void _focus(AppWindow window) {
    if (!_hadMoreWindows) return;
    final platform = SemanticsBinding.instance.platformDispatcher;
    final view = _open.value[window] ?? platform.implicitView;
    if (view == null) return;
    platform.onViewFocusChange?.call(
      ViewFocusEvent(
        viewId: view.viewId,
        state: ViewFocusState.focused,
        direction: ViewFocusDirection.undefined,
      ),
    );
  }

  /// Comes even while Apollo is hidden.
  Future<void> _nextFrame() {
    SchedulerBinding.instance.scheduleForcedFrame();
    return SchedulerBinding.instance.endOfFrame;
  }

  /// The Mac names Apollo's own window for whatever VoiceOver presses:
  /// https://github.com/flutter/flutter/issues/199629. Except for the root,
  /// which is always 0, no two windows share the id of a node.
  int _viewOf(SemanticsActionEvent action) {
    if (action.nodeId == 0) return action.viewId;
    for (final view in RendererBinding.instance.renderViews) {
      final nodes = view.owner?.semanticsOwner;
      if (nodes?.getSemanticsNode(action.nodeId) != null) {
        return view.flutterView.viewId;
      }
    }
    return action.viewId;
  }
}
