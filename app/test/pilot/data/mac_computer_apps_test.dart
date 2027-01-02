import 'package:apollo/pilot/data/mac_computer_apps.dart';
import 'package:apollo/pilot/domain/computer_apps.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _calculator = ComputerApp(
  id: '/System/Applications/Calculator.app',
  names: ['Rechner', 'Calculator'],
);
const _apollo = ComputerApp(
  id: '/Applications/Apollo.app',
  names: ['Apollo'],
  isApollo: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacComputerApps', () {
    const channel = MethodChannel('apollo/computer-apps');
    const apps = MacComputerApps(channel);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <(String, Object?)>[];
    String? problem;

    setUp(() {
      calls.clear();
      problem = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        if (problem case final code?) throw PlatformException(code: code);
        if (call.method != 'installed') return null;
        return [
          for (final app in [_calculator, _apollo])
            {'id': app.id, 'names': app.names, 'isApollo': app.isApollo},
        ];
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('should list the apps and open one of them', () async {
      expect(await apps.installed(), [_calculator, _apollo]);

      calls.clear();
      await apps.open(_calculator);

      expect(calls, [('open', _calculator.id)]);
    });

    test('should never open Apollo', () async {
      await expectLater(apps.open(_apollo), throwsA(AppsFailure.failed));

      expect(calls, isEmpty);
    });

    test(
      'should turn links that no Mac app opens into ones of Apple',
      () async {
        const links = {
          'https://example.com/a?b=c#d': 'https://example.com/a?b=c#d',
          'mailto:sam@example.com': 'mailto:sam@example.com',
          'smsto:+4930123456?body=hi': 'sms:+4930123456?body=hi',
          'geo:52.5,13.4': 'maps://?q=52.5,13.4',
          'geo:52.5,13.4;u=35?z=12': 'maps://?q=52.5,13.4',
          'geo:0,0?q=caf%C3%A9': 'maps://?q=caf%C3%A9',
          'geo:52.5,13.4?z=12&q=bakery': 'maps://?q=bakery&sll=52.5,13.4',
        };

        for (final link in links.keys) {
          await apps.openLink(link);
        }

        expect(calls, [for (final link in links.values) ('openLink', link)]);
      },
    );

    test('should tell why an app or link did not open', () async {
      problem = 'notFound';
      await expectLater(
        apps.openLink('tel:+4930123456'),
        throwsA(AppsFailure.notFound),
      );

      problem = 'something else';
      await expectLater(apps.open(_calculator), throwsA(AppsFailure.failed));
    });
  });
}
