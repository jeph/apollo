import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/notifications/presentation/notification_permission_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_widget_helpers.dart';

void main() {
  group('NotificationPermissionScreen', () {
    testWidgets('should block competing choices until permission resolves', (
      tester,
    ) async {
      final request = Completer<void>();
      final choices = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: NotificationPermissionScreen(
            onAllow: () {
              choices.add('allow');
              return request.future;
            },
            onSkip: () => choices.add('skip'),
          ),
        ),
      );
      final allow = find.text('Allow notifications');
      final skip = find.text('Not now');
      await tester.ensureVisible(skip);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(allow),
        isSemantics(label: 'Allow notifications', isButton: true),
      );
      expect(
        tester.getSemantics(allow).parent,
        isNot(isSemantics(isButton: true)),
      );

      await tester.tap(allow);
      await tester.tap(allow);
      await tester.tap(skip);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester.getSemantics(allow),
        isSemantics(
          label: 'Requesting permission\nAllow notifications',
          isLiveRegion: true,
          isButton: true,
          isEnabled: false,
        ),
      );
      await tester.tap(allow);
      await tester.tap(skip);
      expect(choices, ['allow']);

      request.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.tap(skip);
      expect(choices, ['allow', 'skip']);
    });

    testWidgets(
      'should let users skip without a prompt at large text sizes',
      (tester) async {
        useWindowSize(const Size(320, 480));
        final choices = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 480),
                textScaler: TextScaler.linear(2),
              ),
              child: NotificationPermissionScreen(
                onAllow: () async => choices.add('allow'),
                onSkip: () => choices.add('skip'),
              ),
            ),
          ),
        );

        final skip = find.text('Not now');
        await tester.ensureVisible(skip);
        await tester.pumpAndSettle();
        expect(find.text('Allow notifications').hitTestable(), findsOneWidget);
        await tester.tap(skip);

        expect(choices, ['skip']);
      },
      variant: const TargetPlatformVariant(<TargetPlatform>{
        TargetPlatform.android,
        TargetPlatform.macOS,
      }),
    );
  });
}
