import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/apollo_app.dart';
import '../support/pairing_fakes.dart';

const _onMac = TargetPlatformVariant({TargetPlatform.macOS});

void main() {
  group('TextFieldSemantics', () {
    testWidgets('should show the pairing page outside the code field', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApollo(tester);

      expect(_nodesInTextFields(tester), isEmpty);
      expect(
        tester.getSemantics(find.byType(TextField)).label,
        'Type or paste pairing code',
      );
      semantics.dispose();
    }, variant: _onMac);

    testWidgets('should show the buttons outside the composer and the search', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApollo(tester, gateway: buildTestPairedGateway());
      expect(_nodesInTextFields(tester), isEmpty);

      await tester.enterText(_composer, 'Hello');
      await tester.enterText(_search, 'trip');
      await tester.pumpAndSettle();

      expect(_nodesInTextFields(tester), isEmpty);
      expect(
        tester.getSemantics(find.byTooltip('Send message')),
        matchesSemantics(
          label: 'Send message',
          tooltip: 'Send message',
          isButton: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      semantics.dispose();
    }, variant: _onMac);

    testWidgets(
      'should keep the keyboard when a button over a field is clicked',
      (tester) async {
        await pumpApollo(tester, gateway: buildTestPairedGateway());
        await tester.enterText(_search, 'trip');
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Clear search'));
        await tester.pumpAndSettle();

        final input = tester.widget<EditableText>(
          find.descendant(of: _search, matching: find.byType(EditableText)),
        );
        expect(input.controller.text, isEmpty);
        expect(input.focusNode.hasFocus, isTrue);
      },
      variant: _onMac,
    );

    testWidgets('should keep the fields that the Mac types into', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApollo(tester, gateway: buildTestPairedGateway());

      for (final field in [_composer, _search]) {
        final input = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        final empty = tester.getSemantics(input).id;
        await tester.enterText(field, 'Hello');
        await tester.pumpAndSettle();
        final filled = tester.getSemantics(input).id;
        await tester.enterText(field, '');
        await tester.pumpAndSettle();

        expect([filled, tester.getSemantics(input).id], [empty, empty]);
      }
      semantics.dispose();
    }, variant: _onMac);
  });
}

final Finder _composer = find.byKey(
  const ValueKey<String>('chat-composer-input'),
);
final Finder _search = find.widgetWithText(TextField, 'Search conversations');

/// What a Mac would hide from VoiceOver.
List<String> _nodesInTextFields(WidgetTester tester) {
  final hidden = <String>[];
  void visit(SemanticsNode node, {required bool inField}) {
    if (inField) hidden.add(node.toStringShort());
    final isField = node.flagsCollection.isTextField;
    node.visitChildren((child) {
      visit(child, inField: inField || isField);
      return true;
    });
  }

  final view = tester.binding.renderViews.single;
  visit(view.owner!.semanticsOwner!.rootSemanticsNode!, inField: false);
  return hidden;
}
