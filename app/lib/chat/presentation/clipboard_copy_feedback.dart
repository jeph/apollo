import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const copiedFeedbackDuration = Duration(seconds: 2);

mixin ClipboardCopyFeedbackMixin<T extends StatefulWidget> on State<T> {
  bool _copied = false;
  Timer? _copiedResetTimer;

  bool get isCopied => _copied;

  Future<void> copyTextWithFeedback(String text) async {
    if (text.isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    _copiedResetTimer?.cancel();
    setState(() => _copied = true);
    _copiedResetTimer = Timer(copiedFeedbackDuration, () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }
}
