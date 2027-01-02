import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WindowStateObserver', () {
    testWidgets('should follow the whole app where no window is told apart', (
      tester,
    ) async {
      _tellApp(tester, AppLifecycleState.resumed);
      final probe = await _pumpProbe(tester, null);

      const states = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      for (final state in states) {
        _tellApp(tester, state);
        expect(probe.windowState, state);
      }

      expect(probe.heard, states);
    });

    testWidgets('should follow the app until the window reports', (
      tester,
    ) async {
      _tellApp(tester, AppLifecycleState.resumed);
      final window = _window(null);
      final probe = await _pumpProbe(tester, window);

      _tellApp(tester, AppLifecycleState.inactive);
      window.value = (isVisible: true, hasFocus: true);

      expect(probe.heard, [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      expect(probe.windowState, AppLifecycleState.resumed);
    });

    testWidgets('should keep a closed window hidden while the app goes on', (
      tester,
    ) async {
      _tellApp(tester, AppLifecycleState.resumed);
      final window = _window((isVisible: true, hasFocus: true));
      final probe = await _pumpProbe(tester, window);

      window.value = (isVisible: false, hasFocus: false);
      _tellApp(tester, AppLifecycleState.inactive);
      _tellApp(tester, AppLifecycleState.resumed);

      expect(probe.heard, [AppLifecycleState.hidden]);
      expect(probe.windowState, AppLifecycleState.hidden);
    });
  });
}

ValueNotifier<AppWindowState?> _window(AppWindowState? state) {
  final window = ValueNotifier(state);
  addTearDown(window.dispose);
  return window;
}

void _tellApp(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.handleAppLifecycleStateChanged(state);

Future<_ProbeState> _pumpProbe(
  WidgetTester tester,
  ValueNotifier<AppWindowState?>? window,
) async {
  const probe = _Probe();
  await tester.pumpWidget(
    window == null ? probe : WindowStateScope(state: window, child: probe),
  );
  return tester.state(find.byType(_Probe));
}

class const _Probe() extends StatefulWidget {
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState()
    extends State<_Probe>
    with WidgetsBindingObserver, WindowStateObserver {
  final heard = <AppLifecycleState>[];

  @override
  void didChangeWindowState(AppLifecycleState state) => heard.add(state);

  @override
  Widget build(BuildContext context) => const SizedBox();
}
