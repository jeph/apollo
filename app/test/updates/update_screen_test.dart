import 'dart:async';

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/presentation/pairing_error_screens.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/updates/data/android_updates.dart';
import 'package:apollo/updates/presentation/update_scope.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/appearance_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Updates', () {
    const channel = MethodChannel('apollo/updates');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Map<String, Object?> status;
    late AppearanceController appearance;

    setUp(() {
      appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      status = {
        'installed': '1.0.0',
        'checks': true,
        'downloads': false,
        'allowed': false,
        'phase': 'idle',
      };
    });

    tearDown(() {
      appearance.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });

    Future<void> changed(WidgetTester tester) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('changed')),
        null,
      );
      await tester.pump();
    }

    Future<void> resume(WidgetTester tester) async {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    Future<void> openSettings(WidgetTester tester) async {
      await tester.pumpWidget(
        UpdateScope(
          updates: const AndroidUpdates(channel),
          child: MaterialApp(
            home: UnpairedSettingsScreen(appearanceController: appearance),
          ),
        ),
      );
      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
    }

    testWidgets('should wait for Install after download and permission grant', (
      tester,
    ) async {
      status.addAll({
        'version': '1.1.0',
        'size': 32500000,
        'notes': 'Improved voice messages.',
      });
      final actions = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return status;
        actions.add(call.method);
        if (call.method == 'download') {
          status.addAll({'phase': 'downloading', 'progress': 46});
        }
        return null;
      });
      await openSettings(tester);
      expect(find.text('Apollo 1.1.0 · 32.5 MB'), findsOneWidget);

      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();
      expect(find.textContaining('46%'), findsOneWidget);
      expect(find.text('Install'), findsNothing);
      status['phase'] = 'ready';
      await changed(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open settings'));
      await resume(tester);
      expect(find.textContaining('Allow from this source'), findsOneWidget);
      expect(find.text('Install'), findsNothing);

      await tester.tap(find.text('Open settings'));
      status['allowed'] = true;
      await resume(tester);
      expect(actions, ['download', 'permission', 'permission']);
      await tester.tap(find.text('Install'));
      await tester.pumpAndSettle();
      expect(actions, ['download', 'permission', 'permission', 'install']);
    });

    testWidgets('should keep the ready state when an older notification '
        'response arrives late', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final pending = Completer<Map<String, Object?>>();
      final oldStatus = {...status, 'phase': 'downloading', 'open': true};
      messenger.setMockMethodCallHandler(channel, (call) => pending.future);
      await tester.pumpWidget(
        UpdateScope(
          updates: const AndroidUpdates(channel),
          onOpen: () => unawaited(openUpdates(navigator.currentState!)),
          child: MaterialApp(navigatorKey: navigator, home: const SizedBox()),
        ),
      );
      status.addAll({'phase': 'ready', 'version': '1.2.0', 'allowed': true});
      messenger.setMockMethodCallHandler(channel, (call) async => status);
      await changed(tester);

      pending.complete(oldStatus);
      await tester.pumpAndSettle();

      expect(find.text('Ready to install'), findsOneWidget);
      expect(find.text('Install'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Updates'), findsNothing);
    });

    testWidgets('should allow manual checks after an error when daily checks '
        'are off and the gateway is incompatible', (tester) async {
      status.addAll({
        'checks': false,
        'checked': 1797105600000,
        'error': 'Couldn’t reach GitHub.',
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return status;
        if (call.method == 'check') {
          status.addAll({'version': '2.0.0', 'error': null});
        }
        return null;
      });
      await tester.pumpWidget(
        UpdateScope(
          updates: const AndroidUpdates(channel),
          child: MaterialApp(
            home: ProtocolVersionMismatchScreen(
              mismatch: const ProtocolMismatch(
                appProtocolVersion: 1,
                pluginMinProtocolVersion: 2,
                pluginMaxProtocolVersion: 2,
              ),
              onRetry: () => fail('Unexpected gateway check'),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Updates'));
      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t reach GitHub.'), findsOneWidget);
      expect(find.text('Up to date'), findsNothing);

      await tester.tap(find.text('Check now'));
      await tester.pumpAndSettle();

      expect(find.text('Couldn’t reach GitHub.'), findsNothing);
      expect(find.text('Apollo 2.0.0'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);
    });

    testWidgets('should preserve Wi-Fi download preferences across pauses '
        'in daily checks', (tester) async {
      final saves = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return status;
        if (call.method == 'preferences') {
          saves.add(call.arguments);
          status.addAll(
            Map<String, Object?>.from(call.arguments as Map<Object?, Object?>),
          );
        }
        return null;
      });
      await openSettings(tester);

      await tester.tap(find.text('Auto-download on Wi-Fi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check daily'));
      await tester.pumpAndSettle();
      expect(find.text('Auto-download on Wi-Fi'), findsNothing);
      await tester.tap(find.text('Check daily'));
      await tester.pumpAndSettle();

      expect(saves, [
        {'checks': true, 'downloads': true},
        {'checks': false, 'downloads': true},
        {'checks': true, 'downloads': true},
      ]);
    });
  });
}
