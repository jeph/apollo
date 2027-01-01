import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a page of the settings, and the pages it opens, in one dialog.
class const SettingsDialog({required final Widget page, super.key})
    extends StatefulWidget {
  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState() extends State<SettingsDialog> {
  final _pages = GlobalKey<NavigatorState>();

  void _closeSettings() =>
      Navigator.of(context).popUntil((route) => route.isFirst);

  @override
  Widget build(BuildContext context) => KeyboardShortcuts(
    bindings: {
      appShortcut(LogicalKeyboardKey.comma): _closeSettings,
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          popSettingsPage(_pages.currentState!),
    },
    child: Dialog(
      insetPadding: const EdgeInsets.all(22),
      constraints: const BoxConstraints(maxWidth: 430, maxHeight: 680),
      clipBehavior: Clip.antiAlias,
      child: Navigator(
        key: _pages,
        onGenerateRoute: (_) =>
            MaterialPageRoute<void>(builder: (_) => widget.page),
      ),
    ),
  );
}
