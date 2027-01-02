import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/apollo_app.dart';
import '../support/pairing_fakes.dart';

const _onMac = TargetPlatformVariant({TargetPlatform.macOS});

void main() {
  group('Buttons that only have an icon', () {
    testWidgets('should have a name while pairing', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApollo(tester);

      expect(_unnamedButtons(tester), isEmpty);
      semantics.dispose();
    }, variant: _onMac);

    testWidgets('should have a name in the chat and the sidebar', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApollo(tester, gateway: buildTestPairedGateway());
      await tester.enterText(
        find.widgetWithText(TextField, 'Search conversations'),
        'trip',
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Attach photos or files'), findsOneWidget);
      expect(find.bySemanticsLabel('Clear search'), findsOneWidget);
      expect(_unnamedButtons(tester), isEmpty);

      await tester.tap(find.byTooltip('Collapse sidebar'));
      await tester.pumpAndSettle();

      expect(_unnamedButtons(tester), isEmpty);
      semantics.dispose();
    }, variant: _onMac);

    testWidgets('should have a name in the Inbox and the settings', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApollo(tester, gateway: buildTestPairedGateway());
      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(_unnamedButtons(tester), isEmpty);

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      expect(_unnamedButtons(tester), isEmpty);
      semantics.dispose();
    }, variant: _onMac);
  });
}

List<String> _unnamedButtons(WidgetTester tester) {
  final unnamed = <String>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.hasAction(SemanticsAction.tap) &&
        !data.flagsCollection.isTextField &&
        data.label.isEmpty) {
      unnamed.add('$node');
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  final view = tester.binding.renderViews.single;
  visit(view.owner!.semanticsOwner!.rootSemanticsNode!);
  return unnamed;
}
