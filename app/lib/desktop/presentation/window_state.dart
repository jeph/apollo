import 'package:apollo/desktop/domain/app_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Tells everything in one of Apollo's windows about the state of that window.
/// It is null until the platform reports one.
class const WindowStateScope({
  required final ValueListenable<AppWindowState?> state,
  required super.child,
  super.key,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(WindowStateScope oldWidget) => false;
}

/// Follows the window that shows this widget. Where the platform doesn't tell
/// windows apart, as on a phone, that is the state of the whole app.
mixin WindowStateObserver<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver {
  ValueListenable<AppWindowState?>? _window;

  AppLifecycleState? get windowState => switch (_window?.value) {
    null => WidgetsBinding.instance.lifecycleState,
    (isVisible: false, hasFocus: _) => AppLifecycleState.hidden,
    (isVisible: true, hasFocus: false) => AppLifecycleState.inactive,
    (isVisible: true, hasFocus: true) => AppLifecycleState.resumed,
  };

  void didChangeWindowState(AppLifecycleState state);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _window = context.getInheritedWidgetOfExactType<WindowStateScope>()?.state
      ?..addListener(_onWindowChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_window?.value == null) didChangeWindowState(state);
  }

  void _onWindowChanged() {
    if (windowState case final state?) didChangeWindowState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _window?.removeListener(_onWindowChanged);
    super.dispose();
  }
}
