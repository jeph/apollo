import 'dart:ui';

import 'package:apollo/desktop/data/app_window_views.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/presentation/app_windows.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _sheetView = 7;

void main() {
  group('AppWindows', () {
    testWidgets('should draw an opened window next to Apollo', (tester) async {
      await _pumpApollo(tester);

      await _open(tester);

      expect(find.text('Main'), findsOneWidget);
      expect(View.of(tester.element(find.text('Sheet'))).viewId, _sheetView);
    });

    testWidgets('should keep what Apollo shows when a window closes', (
      tester,
    ) async {
      await _pumpApollo(tester);
      await _open(tester);
      await tester.enterText(find.byKey(_mainField), 'half a thought');

      await _tell(tester, 'close', 'sheet');

      expect(find.text('Sheet'), findsNothing);
      expect(find.text('half a thought'), findsOneWidget);
    });

    testWidgets('should type into the window that gets the keyboard', (
      tester,
    ) async {
      await _pumpApollo(tester);
      await _open(tester);
      await tester.tap(find.byKey(_mainField));
      await _tellFocus(tester, 'sheet');
      await tester.tap(find.byKey(_sheetField));
      await tester.pump();

      await _tellFocus(tester, 'main');

      expect(_hasFocus(tester, _mainField), isTrue);
      expect(_hasFocus(tester, _sheetField), isFalse);
    });

    testWidgets('should go on typing where the cursor was', (tester) async {
      await _pumpApollo(tester);
      await tester.enterText(find.byKey(_mainField), 'half a thought');
      await _open(tester);
      await _tellFocus(tester, 'sheet');
      await tester.tap(find.byKey(_sheetField));
      await tester.pump();

      await _tell(tester, 'states', {
        'main': {'isVisible': true, 'hasFocus': true},
      });
      await _tell(tester, 'close', 'sheet');

      expect(_hasFocus(tester, _mainField), isTrue);
      expect(
        _editable(tester, _mainField).textEditingValue.selection,
        const TextSelection.collapsed(offset: 14),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('should press a button that VoiceOver looks for in Apollo', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var presses = 0;
      await _pumpApollo(tester, onPressed: () => presses++);
      await _open(tester);

      tester.platformDispatcher.onSemanticsActionEvent!(
        SemanticsActionEvent(
          type: SemanticsAction.tap,
          viewId: tester.view.viewId,
          nodeId: tester.getSemantics(find.text('Press')).id,
        ),
      );

      expect(presses, 1);
      semantics.dispose();
    });
  });
}

const _mainField = ValueKey<String>('main');
const _sheetField = ValueKey<String>('sheet');

Future<void> _pumpApollo(WidgetTester tester, {VoidCallback? onPressed}) async {
  final performAction = tester.platformDispatcher.onSemanticsActionEvent;
  addTearDown(
    () => tester.platformDispatcher.onSemanticsActionEvent = performAction,
  );
  final views = AppWindowViews(
    const MethodChannel('apollo/windows'),
    find: ({required id}) => id == _sheetView ? _SheetView(tester.view) : null,
  )..start();
  await tester.pumpWidget(
    AppWindows(
      open: views.open,
      states: views.states,
      content: {
        AppWindow.sheet: (_) => _Window('Sheet', _sheetField, onPressed),
      },
      child: const _Window('Main', _mainField, null),
    ),
  );
}

Future<void> _open(WidgetTester tester) =>
    _tell(tester, 'open', {'window': 'sheet', 'view': _sheetView});

Future<void> _tell(WidgetTester tester, String method, Object arguments) async {
  final answer = tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'apollo/windows',
    const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)),
    null,
  );
  await tester.pump();
  expect(const StandardMethodCodec().decodeEnvelope((await answer)!), isNull);
  await tester.pump();
}

Future<void> _tellFocus(WidgetTester tester, String focused) =>
    _tell(tester, 'states', {
      for (final window in ['main', 'sheet'])
        window: {'isVisible': true, 'hasFocus': window == focused},
    });

bool _hasFocus(WidgetTester tester, Key field) =>
    _editable(tester, field).widget.focusNode.hasFocus;

EditableTextState _editable(WidgetTester tester, Key field) => tester.state(
  find.descendant(of: find.byKey(field), matching: find.byType(EditableText)),
);

final class _SheetView(FlutterView view) extends TestFlutterView {
  this
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher as TestPlatformDispatcher,
        display: view.display as TestDisplay,
      );

  @override
  int get viewId => _sheetView;
}

class const _Window(
  final String title,
  final Key field,
  final VoidCallback? onPressed,
) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          Text(title),
          TextField(key: field),
          if (onPressed != null)
            TextButton(onPressed: onPressed, child: const Text('Press')),
        ],
      ),
    ),
  );
}
