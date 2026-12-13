import 'dart:convert';
import 'dart:io';

import 'package:apollo/updates/data/github_desktop_releases.dart';
import 'package:apollo/updates/data/shared_preferences_update_store.dart';
import 'package:apollo/updates/domain/desktop_release.dart';
import 'package:apollo/updates/domain/desktop_updates.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:apollo/updates/presentation/update_scope.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _mac = 'apollo-v0.1.10-macos-universal.dmg';
const _windows = 'apollo-v0.1.10-windows-x64.zip';
const _digest =
    'sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
const Map<String, Object> _asset = {'name': _mac, 'size': 3, 'digest': _digest};

Map<String, Object?> _release() => {
  'draft': false,
  'prerelease': false,
  'tag_name': 'v0.1.10',
  'body': "Install Apollo\n## What's Changed\nOlá 世界\n**Full Changelog**",
  'assets': [
    {'name': 'apollo-v0.1.10.apk'},
    _asset,
    {..._asset, 'name': _windows},
  ],
};

void main() {
  group('Desktop updates', () {
    late Directory cache;
    late DateTime now;
    late Map<String, Object?> metadata;
    late List<Uri> opened;
    late List<Uri> requests;
    late String payload;
    late String redirect;
    late int statusCode;

    setUp(() {
      final previous = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
      cache = Directory.systemTemp.createTempSync('apollo updates ');
      addTearDown(() => cache.deleteSync(recursive: true));
      now = DateTime(2026, 12, 12);
      metadata = _release();
      opened = [];
      requests = [];
      payload = 'abc';
      redirect = 'https://release-assets.githubusercontent.com/file';
      statusCode = 200;
    });

    DesktopUpdates app({
      DesktopPackage package = DesktopPackage.windows,
      String installed = '0.1.9+45',
      Future<DesktopRelease?> Function(String)? latest,
    }) {
      final releases = GitHubDesktopReleases(
        package: package,
        createClient: () => MockClient((request) async {
          requests.add(request.url);
          if (request.url.host == 'api.github.com') {
            return http.Response.bytes(
              utf8.encode(jsonEncode(metadata)),
              statusCode,
            );
          }
          if (request.url.host == 'github.com') {
            return http.Response(
              '',
              302,
              isRedirect: true,
              headers: {'location': redirect},
            );
          }
          return http.Response(payload, 200);
        }),
        cacheDirectory: () async => cache,
        launch: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      return DesktopUpdates(
        installedVersion: () async => installed,
        store: SharedPreferencesUpdateStore(SharedPreferencesAsync()),
        latestRelease: latest ?? releases.latest,
        packages: releases,
        now: () => now,
      );
    }

    testWidgets(
      'should announce once, check daily and open the desktop update dialog',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(1180, 900);
        addTearDown(tester.view.reset);
        final navigator = GlobalKey<NavigatorState>();
        final announcements = <String>[];
        final mac = defaultTargetPlatform == TargetPlatform.macOS;
        var checks = 0;
        final updates = app(
          package: mac ? DesktopPackage.macOS : DesktopPackage.windows,
          latest: (_) async {
            checks++;
            return DesktopRelease(
              version: '0.1.10',
              size: 3,
              digest: _digest,
              notes: 'Olá 世界',
            );
          },
        );
        await tester.pumpWidget(
          UpdateScope(
            updates: updates,
            onOpen: () => openUpdates(navigator.currentState!),
            onAvailable: announcements.add,
            child: MaterialApp(
              navigatorKey: navigator,
              home: const Scaffold(body: UpdatesEntry()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Updates'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(
          find.text(mac ? 'Download DMG in browser' : 'Download update'),
          findsOneWidget,
        );
        expect(
          find.text('Download automatically'),
          mac ? findsNothing : findsOneWidget,
        );
        expect(find.text('Auto-download on Wi-Fi'), findsNothing);
        expect(find.text('Olá 世界'), findsOneWidget);
        expect(announcements, ['0.1.10']);
        const day = Duration(days: 1);
        now = now.add(day);
        await tester.pump(day);
        await tester.pumpAndSettle();
        expect(checks, 2);
        expect(announcements, ['0.1.10']);
        await tester.tap(find.text('Check daily'));
        await tester.pumpAndSettle();
        now = now.add(day);
        await tester.pump(day);
        expect(checks, 2);
        await tester.pumpWidget(const SizedBox());
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
      }),
    );

    test(
      'should leave Mac downloads to the browser after a user action',
      () async {
        final updates = app(package: DesktopPackage.macOS);
        await updates.status();
        await updates.preferences(checks: true, downloads: true);
        await updates.run(UpdateAction.check);
        expect(opened, isEmpty);
        await updates.run(UpdateAction.download);
        expect(
          opened.single.toString(),
          'https://github.com/jeph/apollo/releases/download/v0.1.10/$_mac',
        );
        expect((await updates.status()).status.phase, UpdatePhase.idle);
        expect(cache.listSync(), isEmpty);
      },
    );

    test('should open only the verified ZIP after explicit consent', () async {
      final updates = app();
      await updates.status();
      await updates.run(UpdateAction.check);
      final report = await updates.status();
      expect(report.status.installed, '0.1.9');
      expect(report.status.version, '0.1.10');
      expect(report.status.notes, 'Olá 世界');
      expect(report.announce, isFalse);
      await updates.run(UpdateAction.download);
      expect(requests.map((uri) => uri.toString()), [
        'https://api.github.com/repos/jeph/apollo/releases/latest',
        'https://github.com/jeph/apollo/releases/download/v0.1.10/$_windows',
        'https://release-assets.githubusercontent.com/file',
      ]);
      expect(opened, isEmpty);
      final restarted = app();
      expect((await restarted.status()).status.phase, UpdatePhase.ready);
      await restarted.run(UpdateAction.install);
      expect(opened.single.path, endsWith('.zip'));
      expect(File.fromUri(opened.single).readAsStringSync(), 'abc');
      final upgraded = app(installed: '0.1.10');
      expect((await upgraded.status()).status.version, isNull);
      expect(cache.listSync(), isEmpty);
    });

    test(
      'should refuse a modified archive even when the size is unchanged',
      () async {
        final updates = app();
        await updates.status();
        await updates.run(UpdateAction.check);
        await updates.preferences(checks: true, downloads: true);
        final file = (cache.listSync().single as File)
          ..writeAsStringSync('bad');
        await updates.run(UpdateAction.install);
        expect(opened, isEmpty);
        final status = (await updates.status()).status;
        expect(status.phase, UpdatePhase.idle);
        expect(status.error, contains('verification failed'));
        expect(file.existsSync(), isFalse);
      },
    );

    test('should stop before following a redirect outside GitHub', () async {
      redirect = 'https://github.com.example.org/update.dmg';
      final updates = app();
      await updates.status();
      await updates.run(UpdateAction.check);
      await updates.run(UpdateAction.download);
      expect(requests.map((request) => request.host), [
        'api.github.com',
        'github.com',
      ]);
      expect(cache.listSync(), isEmpty);
      expect((await updates.status()).status.phase, UpdatePhase.idle);
    });

    for (final data in ['ab', 'bad', 'abcd']) {
      test(
        'should discard an invalid download of ${data.length} bytes',
        () async {
          payload = data;
          final updates = app();
          await updates.status();
          await updates.run(UpdateAction.check);
          await updates.run(UpdateAction.download);
          expect(cache.listSync(), isEmpty);
          expect((await updates.status()).status.error, isNotNull);
        },
      );
    }

    test(
      'should preserve disabled checks and cooldown after a failed check',
      () async {
        final updates = app();
        await updates.status();
        await updates.preferences(checks: false, downloads: false);
        statusCode = 403;
        await updates.run(UpdateAction.check);
        final restarted = app();
        final report = await restarted.status();
        expect(report.status.checks, isFalse);
        expect(report.status.checked, isNull);
        expect(report.status.error, contains('GitHub'));
        statusCode = 200;
        await restarted.run(UpdateAction.check);
        expect(requests, hasLength(1));
        now = now.add(const Duration(minutes: 1));
        await restarted.run(UpdateAction.check);
        expect((await restarted.status()).status.version, '0.1.10');
      },
    );

    test('should skip a downgrade even if no desktop packages exist', () async {
      metadata['assets'] = <Object?>[];
      final updates = app(installed: '0.2.0');
      await updates.status();
      await updates.run(UpdateAction.check);
      final status = (await updates.status()).status;
      expect(status.checked, now);
      expect(status.version, isNull);
      expect(status.error, isNull);
    });

    for (final (description, changes) in <(String, Map<String, Object?>)>[
      ('prerelease', {'prerelease': true}),
      ('malformed version', {'tag_name': 'v0.1.10/other'}),
      (
        'missing DMG',
        {
          'assets': [
            {'name': _windows},
          ],
        },
      ),
      (
        'ambiguous DMG',
        {
          'assets': [_asset, _asset],
        },
      ),
      (
        'missing checksum',
        {
          'assets': [
            {'name': _mac, 'size': 3},
          ],
        },
      ),
    ]) {
      test('should reject a $description without offering an update', () async {
        metadata.addAll(changes);
        final updates = app(package: DesktopPackage.macOS);
        await updates.status();
        await updates.run(UpdateAction.check);
        final status = (await updates.status()).status;
        expect(status.error, contains('verify'));
        expect(status.version, isNull);
        expect(status.checked, isNull);
      });
    }
  });
}
