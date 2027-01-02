import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:apollo/desktop/presentation/assistant_shortcut.dart';
import 'package:apollo/desktop/presentation/shortcut_keys.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the shortcut and records another one.
class const ShortcutRow({
  required final AssistantShortcut shortcut,
  required final String systemName,
  super.key,
}) extends StatefulWidget {
  @override
  State<ShortcutRow> createState() => _ShortcutRowState();
}

class _ShortcutRowState()
    extends State<ShortcutRow>
    with WidgetsBindingObserver, WindowStateObserver {
  final _focus = FocusNode(canRequestFocus: false);
  bool _isRecording = false;
  String? _error;

  // The focus stays here when only the window closes.
  @override
  void didChangeWindowState(AppLifecycleState state) {
    if (_isRecording && state != AppLifecycleState.resumed) _stop();
  }

  @override
  void dispose() {
    if (_isRecording) unawaited(widget.shortcut.resume());
    _focus.dispose();
    super.dispose();
  }

  void _record() {
    if (_isRecording) return;
    setState(() {
      _isRecording = true;
      _error = null;
    });
    _focus
      ..canRequestFocus = true
      ..requestFocus();
    unawaited(widget.shortcut.pause());
  }

  void _stop() {
    _endRecording();
    unawaited(widget.shortcut.resume());
  }

  void _endRecording() {
    setState(() => _isRecording = false);
    _focus.canRequestFocus = false;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_isRecording) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final keys = heldKeys(event);
    if (keys == null) return KeyEventResult.handled;
    if (event.logicalKey == LogicalKeyboardKey.escape && !keys.hasModifier) {
      _stop();
    } else if (keys.isFreeInApps) {
      unawaited(_choose(keys));
    } else {
      setState(
        () => _error =
            'Other apps need ${describeKeys(keys)}. Hold more keys with it, '
            'such as ${usesCommandKey ? '⌃ and ⌥' : 'Ctrl and Alt'}.',
      );
    }
    return KeyEventResult.handled;
  }

  Future<void> _choose(KeyCombination keys) async {
    _endRecording();
    String? error;
    try {
      if (!await widget.shortcut.choose(keys)) error = _refusal(keys);
    } on Exception {
      error = 'Couldn’t save this setting. Try again.';
    }
    if (mounted) setState(() => _error = error);
  }

  String _refusal(KeyCombination keys) =>
      '${widget.systemName} or another app already uses ${describeKeys(keys)}.';

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: _onKey,
    onFocusChange: (hasFocus) {
      if (!hasFocus && _isRecording) _stop();
    },
    child: ListenableBuilder(
      listenable: widget.shortcut,
      builder: (context, _) => _row(),
    ),
  );

  Widget _row() {
    final AssistantShortcut(:keys, :usual, :isRefused) = widget.shortcut;
    return ApolloSettingRow(
      icon: Icons.keyboard_outlined,
      title: 'Shortcut',
      description: _isRecording
          ? 'Press the new shortcut, or Esc to cancel'
          : 'Opens the assistant from any app',
      error: _error ?? (isRefused && !_isRecording ? _refusal(keys) : null),
      value: _isRecording ? null : describeKeys(keys),
      onTap: _record,
      action: _isRecording || keys == usual
          ? null
          : (
              label: 'Use ${describeKeys(usual)}',
              onPressed: () => unawaited(_choose(usual)),
            ),
    );
  }
}
