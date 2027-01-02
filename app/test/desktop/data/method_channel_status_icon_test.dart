@TestOn('mac-os || windows')
library;

import 'package:apollo/desktop/data/method_channel_status_icon.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MethodChannelStatusIcon', () {
    const channel = MethodChannel('icon');
    const usual = [
      {'id': 'openAssistant', 'title': 'Open Assistant'},
      {'id': 'openApp', 'title': 'Open Apollo'},
      {'id': 'quit', 'title': 'Quit Apollo'},
    ];

    for (final (call, expected) in [
      (null, {'label': '', 'description': 'Apollo', 'menu': usual}),
      (
        CallKind.live,
        {
          'label': 'Live',
          'description': 'Apollo, Live is on and can hear you in other apps.',
          'menu': [
            {'title': 'Live is on and can hear you in other apps.'},
            {'id': 'hangUp', 'title': 'Hang Up'},
            <String, String>{},
            ...usual,
          ],
        },
      ),
      (
        CallKind.pilot,
        {
          'label': 'Pilot',
          'description': 'Apollo, Pilot is on',
          'menu': [
            {'title': 'Pilot is on'},
            {'id': 'hangUp', 'title': 'Stop Pilot'},
            <String, String>{},
            ...usual,
          ],
        },
      ),
    ]) {
      test('should offer what fits ${call?.label ?? 'no call'}', () async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return null;
            });

        await MethodChannelStatusIcon(
          channel,
          appName: 'Apollo',
        ).show(call: call);

        expect(calls, [isMethodCall('show', arguments: expected)]);
      });
    }
  });
}
