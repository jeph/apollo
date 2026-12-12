import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:apollo/notifications/presentation/in_app_banner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('InAppBanner', () {
    testWidgets(
      'should keep Review tappable on a narrow screen at large type',
      (tester) async {
        var reviews = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.light(),
            home: Center(
              child: SizedBox(
                width: 260,
                child: MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: InAppBanner(
                    title: 'Space on the NAS and external drives',
                    body: 'Waiting for your OK',
                    kind: NoticeKind.approval,
                    onTap: () => reviews++,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Review'));

        expect(reviews, 1);
      },
    );

    testWidgets('should announce a truncated reply in full as one action', (
      tester,
    ) async {
      const body =
          'Booked a table for six at Via Tessa on Saturday at 7:30 PM.';
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: Center(
            child: SizedBox(
              width: 320,
              child: InAppBanner(
                title: 'Dinner on Saturday',
                body: body,
                kind: NoticeKind.reply,
                onTap: () {},
              ),
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.byType(InAppBanner)),
        isSemantics(
          label: 'Dinner on Saturday\n$body',
          isButton: true,
          isLiveRegion: true,
          hasTapAction: true,
        ),
      );
    });
  });
}
