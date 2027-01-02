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

  ValueListenable<Map<AppWindow, FlutterView>> get open => _open;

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
        _open.value = {
          ..._open.value,
          AppWindow.values.byName(window): _find(id: id)!,
        };
        await _nextFrame();
      case ('close', final String window):
        _open.value = {..._open.value}..remove(AppWindow.values.byName(window));
        await _nextFrame();
      case ('focus', final int id):
        SemanticsBinding.instance.platformDispatcher.onViewFocusChange?.call(
          ViewFocusEvent(
            viewId: id,
            state: ViewFocusState.focused,
            direction: ViewFocusDirection.undefined,
          ),
        );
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
