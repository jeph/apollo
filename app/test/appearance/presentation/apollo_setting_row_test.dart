import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _title = 'Accessibility is off';
const _action = 'Open settings';

final class _AndroidLargestText extends TextScaler {
  const new();

  @override
  double scale(double fontSize) =>
      math.max(math.min(fontSize * 2, 40), fontSize);

  @override
  double get textScaleFactor => 2;
}

void main() {
  group('ApolloSettingRow', () {
    Future<void> pump(WidgetTester tester, TextScaler textScaler) =>
        tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.light(),
            home: MediaQuery(
              data: MediaQueryData(textScaler: textScaler),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 360,
                    child: ApolloSettingRow(
                      icon: Icons.accessibility_new_rounded,
                      title: _title,
                      action: (label: _action, onPressed: () {}),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    testWidgets(
      'should be a switch or a button for screen readers, but not both',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  ApolloSettingRow(
                    icon: Icons.notifications_rounded,
                    title: 'Turn on',
                    onTap: () {},
                    trailing: ApolloSwitch(value: true, onChanged: (_) {}),
                  ),
                  ApolloSettingRow(
                    icon: Icons.notifications_rounded,
                    title: 'Open',
                    onTap: () {},
                    trailing: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
          ),
        );

        expect(
          tester.getSemantics(find.text('Turn on')),
          isSemantics(hasToggledState: true, isToggled: true, isButton: false),
        );
        expect(
          tester.getSemantics(find.text('Open')),
          isSemantics(hasToggledState: false, isButton: true),
        );
      },
    );

    testWidgets('should keep a row that opens something apart from its card', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: Scaffold(
            body: ApolloGroupedCard(
              rows: [
                ApolloInfoRow(label: 'Status', value: 'Online', onTap: () {}),
                const ApolloInfoRow(label: 'Gateway', value: 'E142'),
              ],
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.text('Status')),
        isSemantics(label: 'Status\nOnline', isButton: true),
      );
    });

    testWidgets('should put the action beside the text', (tester) async {
      await pump(tester, TextScaler.noScaling);

      expect(
        tester.getTopLeft(find.text(_action)).dx,
        greaterThan(tester.getTopRight(find.text(_title)).dx),
      );
    });

    testWidgets(
      'should put the action below when Android enlarges only small text',
      (tester) async {
        await pump(tester, const _AndroidLargestText());

        expect(
          tester.getTopLeft(find.text(_action)).dy,
          greaterThan(tester.getBottomLeft(find.text(_title)).dy),
        );
      },
    );
  });
}
