import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/presentation/pairing_error_screens.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/updates/data/native_updates.dart';
import 'package:apollo/updates/presentation/update_scope.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/appearance_fakes.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  group('Updates', () {
    const channel = MethodChannel('apollo/updates');
    final messenger = binding.defaultBinaryMessenger;
    late Map<String, Object?> status;
    late AppearanceController appearance;

    setUp(() {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      status = {
        'installed': '1.0.0',
        'checks': true,
        'downloads': false,
        'allowed': false,
        'checking': false,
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

    Widget withUpdates(Widget home) {
      final navigator = GlobalKey<NavigatorState>();
      return UpdateScope(
        updates: const NativeUpdates(channel),
        onOpen: () => unawaited(openUpdates(navigator.currentState!)),
        now: binding.clock.now,
        child: MaterialApp(
          navigatorKey: navigator,
          theme: ApolloTheme.light(),
          home: home,
        ),
      );
    }

    Future<void> openSettings(WidgetTester tester) async {
      await tester.pumpWidget(
        withUpdates(UnpairedSettingsScreen(appearanceController: appearance)),
      );
      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
    }

    testWidgets('should offer an in-place Mac update and let users opt out of '
        'installation on quit', (tester) async {
      status.addAll({'allowed': true, 'downloads': true});
      final actions = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return status;
        if (call.method == 'preferences') {
          final values = call.arguments as Map<Object?, Object?>;
          status['checks'] = values['checks'];
          status['downloads'] = values['downloads'];
        } else {
          actions.add(call.method);
        }
        return null;
      });
      await tester.pumpWidget(
        withUpdates(const Scaffold(body: UpdatesEntry())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Install automatically'));
      await tester.pumpAndSettle();
      expect(status['downloads'], isFalse);
      expect(status['checks'], isTrue);
      await tester.tap(find.text('Check now'));
      status['version'] = '1.1.0';
      await changed(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();
      expect(actions, ['check', 'install']);
    }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

    testWidgets('should keep the controls still and skip loading feedback for '
        'a quick check', (tester) async {
      final actions = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return status;
        actions.add(call.method);
        status['checking'] = true;
        return null;
      });
      await openSettings(tester);
      final check = find.text('Check now');
      final daily = find.text('Check daily');
      final original = tester.getRect(daily);

      await tester.tap(check);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Not checked yet'), findsOneWidget);
      expect(tester.getRect(daily), original);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.tap(check);
      final now = tester.binding.clock.now().millisecondsSinceEpoch;
      status.addAll({
        'checking': false,
        'checked': now,
        'nextManualCheck': now + 60000,
      });
      await changed(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Up to date'), findsOneWidget);
      expect(tester.getRect(daily), original);
      await tester.tap(find.text('Check in 60s'));
      expect(actions, ['check']);
      await tester.pump(const Duration(seconds: 60));
      expect(tester.getRect(daily), original);
      expect(check, findsOneWidget);
    });

    testWidgets('should keep the install action and preferences in place '
        'during a slow check and allow installation during cooldown', (
      tester,
    ) async {
      status.addAll({'phase': 'ready', 'allowed': true, 'version': '1.2.0'});
      final actions = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return status;
        actions.add(call.method);
        if (call.method == 'check') status['checking'] = true;
        return null;
      });
      await openSettings(tester);
      final install = find.text('Install');
      final daily = find.text('Check daily');
      final positions = (tester.getRect(install), tester.getRect(daily));

      await tester.tap(find.text('Check now'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Checking…'), findsOneWidget);
      expect(find.text('Ready to install'), findsOneWidget);
      expect((tester.getRect(install), tester.getRect(daily)), positions);
      await tester.tap(install);
      await tester.tap(find.text('Checking…'));
      expect(actions, ['check']);

      status.addAll({
        'checking': false,
        'nextManualCheck':
            tester.binding.clock.now().millisecondsSinceEpoch + 50000,
      });
      await changed(tester);
      await tester.pumpAndSettle();
      expect((tester.getRect(install), tester.getRect(daily)), positions);
      await tester.tap(install);
      await tester.pumpAndSettle();
      expect(actions, ['check', 'install']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('should block retries after failure even when reopened and '
        'enable them at the deadline', (tester) async {
      final actions = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return status;
        actions.add(call.method);
        status.addAll({
          'error': 'Couldn’t reach GitHub.',
          'nextManualCheck':
              tester.binding.clock.now().millisecondsSinceEpoch + 60000,
        });
        return null;
      });
      await openSettings(tester);
      final daily = find.text('Check daily');
      final original = tester.getRect(daily);
      await tester.tap(find.text('Check now'));
      await tester.pumpAndSettle();
      expect(tester.getRect(daily), original);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
      await resume(tester);
      final deadline = DateTime.fromMillisecondsSinceEpoch(
        status['nextManualCheck']! as int,
      );
      final wait = deadline.difference(tester.binding.clock.now());
      await tester.pump(wait - const Duration(milliseconds: 1));
      expect(find.text('Couldn’t reach GitHub.'), findsOneWidget);
      await tester.tap(find.text('Check in 1s'));
      expect(actions, ['check']);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.tap(find.text('Check now'));
      await tester.pumpAndSettle();
      expect(actions, ['check', 'check']);
      await tester.pumpWidget(const SizedBox());
    });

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
      final pending = Completer<Map<String, Object?>>();
      final oldStatus = {...status, 'phase': 'downloading', 'open': true};
      messenger.setMockMethodCallHandler(channel, (call) => pending.future);
      await tester.pumpWidget(withUpdates(const SizedBox()));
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
        withUpdates(
          ProtocolVersionMismatchScreen(
            mismatch: const ProtocolMismatch(
              pluginProtocolVersion: apolloProtocolVersion + 1,
            ),
            onRetry: () => fail('Unexpected gateway check'),
            onBack: () => fail('Unexpected back'),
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
