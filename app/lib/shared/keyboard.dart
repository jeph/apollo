import 'package:apollo/shared/desktop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

bool get usesCommandKey =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// False while the user touches the screen of a phone or tablet, where focusing
/// a text field would bring up the on-screen keyboard.
bool get isUsingKeyboard =>
    isDesktop ||
    FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

SingleActivator appShortcut(LogicalKeyboardKey key, {bool shift = false}) =>
    SingleActivator(
      key,
      meta: usesCommandKey,
      control: !usesCommandKey,
      shift: shift,
      includeRepeats: false,
    );

SingleActivator get settingsShortcut => appShortcut(LogicalKeyboardKey.comma);

const backShortcut = SingleActivator(
  LogicalKeyboardKey.escape,
  includeRepeats: false,
);

/// Whether an input method still needs the next key to finish its text.
/// Android's input methods take the keys they need before Apollo sees them, and
/// mark ordinary words as composing.
bool isComposing(TextEditingValue value) =>
    defaultTargetPlatform != TargetPlatform.android &&
    value.isComposingRangeValid &&
    !value.composing.isCollapsed;

/// Android's on-screen keyboards can send Enter as a key without a scan code.
/// Flutter then has no physical key for it.
bool isHardwareEnter(KeyEvent event) {
  final isEnter =
      event.logicalKey == LogicalKeyboardKey.enter ||
      event.logicalKey == LogicalKeyboardKey.numpadEnter;
  if (defaultTargetPlatform != TargetPlatform.android) return isEnter;
  return isEnter &&
      (event.physicalKey == PhysicalKeyboardKey.enter ||
          event.physicalKey == PhysicalKeyboardKey.numpadEnter);
}

/// Android's keyboard app can take Enter from a physical keyboard before Apollo
/// sees the key. It reports a send only to fields that offer one.
class const PhysicalKeyboardScope({
  required ValueListenable<bool>? connected,
  required super.child,
  super.key,
}) extends InheritedNotifier<ValueListenable<bool>> {
  this : super(notifier: connected);

  static bool isConnected(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PhysicalKeyboardScope>()
          ?.notifier
          ?.value ??
      false;
}

ValueListenable<bool> watchPhysicalKeyboard(EventChannel channel) {
  final connected = ValueNotifier(false);
  channel.receiveBroadcastStream().cast<bool>().listen(
    (value) => connected.value = value,
  );
  return connected;
}

/// Handles [bindings] while [child] is visible on the current route, even after
/// the focused widget inside it goes away.
class const KeyboardShortcuts({
  required final Map<ShortcutActivator, VoidCallback> bindings,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<KeyboardShortcuts> createState() => _KeyboardShortcutsState();
}

class _KeyboardShortcutsState() extends State<KeyboardShortcuts> {
  final _scope = FocusScopeNode();
  bool _active = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_reclaimFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reclaimFocus();
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_reclaimFocus);
    _scope.dispose();
    super.dispose();
  }

  void _reclaimFocus() {
    final manager = FocusManager.instance;
    final focused = manager.primaryFocus;
    // Flutter parks the focus at the root while a desktop window is inactive.
    if (!_active || focused == null || focused == manager.rootScope) return;
    if (_scope.ancestors.contains(focused)) _scope.requestScopeFocus();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: _active ? widget.bindings : const {},
    child: FocusScope(node: _scope, autofocus: true, child: widget.child),
  );
}
