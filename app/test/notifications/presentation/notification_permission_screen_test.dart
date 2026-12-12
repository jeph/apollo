import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/notifications/presentation/notification_permission_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

      await tester.tap(allow);
      await tester.tap(allow);
      await tester.tap(skip);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(allow);
      await tester.tap(skip);
      expect(choices, ['allow']);

      request.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.tap(skip);
      expect(choices, ['allow', 'skip']);
    });

    testWidgets('should let users skip without a prompt at large text sizes', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 480);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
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
    });
  });
}
