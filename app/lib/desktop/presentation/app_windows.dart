import 'dart:ui';

import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/desktop/presentation/window_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Draws [content] in the windows next to Apollo's own, which shows [child].
/// All of them share what is above this widget.
class const AppWindows({
  required final ValueListenable<Map<AppWindow, FlutterView>> open,
  required final Map<AppWindow, ValueListenable<AppWindowState?>> states,
  required final Map<AppWindow, WidgetBuilder> content,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: open,
    builder: (_, open, child) => ViewAnchor(
      view: ViewCollection(
        views: [
          for (final MapEntry(key: window, value: view) in open.entries)
            WindowView(
              key: ValueKey(view.viewId),
              view: view,
              child: WindowStateScope(
                state: states[window]!,
                child: Builder(builder: content[window]!),
              ),
            ),
        ],
      ),
      child: child!,
    ),
    child: WindowStateScope(state: states[AppWindow.main]!, child: child),
  );
}
